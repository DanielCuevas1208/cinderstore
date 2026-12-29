require "socket"

module Cinderstore
  # A local TCP server that exposes reads, writes, and maintenance commands.
  #
  # Each client connection runs in its own fiber. Commands are newline
  # terminated. See the README for the full protocol reference.
  class Server
    # One parsed command from the wire.
    private record Command, op : String, key : String, value : String?, start : String, finish : String?, limit : Int32
    private record Response, body : String, error_code : Int32?

    getter port : Int32
    getter host : String

    @server : TCPServer?
    @running : Bool
    @ready : Bool

    def initialize(@db : DB, @host : String = "127.0.0.1", @port : Int32 = 7654)
      @server = nil
      @running = true
      @ready = false
    end

    def ready? : Bool
      @ready
    end

    # Accepts connections until a shutdown command arrives.
    def run : Nil
      server = TCPServer.new(@host, @port)
      @server = server
      @port = server.local_address.port
      @ready = true
      puts "Cinderstore #{VERSION}: listening on #{@host}:#{@port}"
      while @running
        begin
          client = server.accept
          spawn handle_client(client)
        rescue ex : IO::Error
          break unless @running
        end
      end
      server.close rescue nil
      @ready = false
    end

    # Stops the accept loop and closes the listening socket.
    def stop : Nil
      @running = false
      @server.try(&.close)
    end

    private def handle_client(client : TCPSocket) : Nil
      shutdown = false
      begin
        while line = client.gets
          line = line.strip
          next if line.empty?
          begin
            command = parse_command(line)
            shutdown = true if command.op == "SHUTDOWN"
            if command.op == "SCAN" || command.op == "SCANPREFIX"
              stream_scan(client, command)
            elsif command.op == "QUERY" || command.op == "QUERYRANGE"
              stream_index_query(client, command)
            else
              response = execute(command)
              if error_code = response.error_code
                client << "ERR #{error_code} #{response.body}\n"
              else
                client << response.body << "\n"
              end
              client.flush
            end
          rescue ex : Error
            client << "ERR #{ex.message}\n"
            client.flush
          end
          break if shutdown
        end
      rescue ex : IO::Error
      ensure
        client.close rescue nil
      end
    end

    private def parse_command(line : String) : Command
      parts = line.split(" ", 3)
      op = parts[0]?.try(&.upcase) || ""
      case op
      when "PUT"
        raise ProtocolError.new("missing key") if parts.size < 2
        raise ProtocolError.new("missing value") if parts.size < 3
        Command.new(op, parts[1], parts[2], "", nil, -1)
      when "GET", "DEL", "DELETE"
        raise ProtocolError.new("missing key") if parts.size < 2
        raise ProtocolError.new("too many arguments") if parts.size > 2
        Command.new(op, parts[1], nil, "", nil, -1)
      when "SCAN"
        tokens = line.split(" ")
        raise ProtocolError.new("too many arguments") if tokens.size > 4
        start = tokens[1]? || ""
        finish = tokens[2]?
        limit = parse_limit(tokens[3]?)
        Command.new(op, "", nil, start, finish, limit)
      when "SCANPREFIX"
        tokens = line.split(" ")
        raise ProtocolError.new("missing prefix") if tokens.size < 2
        raise ProtocolError.new("too many arguments") if tokens.size > 3
        Command.new(op, "", nil, tokens[1], nil, parse_limit(tokens[2]?))
      when "QUERY"
        raise ProtocolError.new("missing index") if parts.size < 2
        raise ProtocolError.new("missing index key") if parts.size < 3
        index_key, limit = parse_query_key_and_limit(parts[2])
        Command.new(op, parts[1], index_key, "", nil, limit)
      when "QUERYRANGE"
        tokens = line.split(" ")
        raise ProtocolError.new("missing index") if tokens.size < 2
        raise ProtocolError.new("too many arguments") if tokens.size > 5
        limit = parse_limit(tokens[4]?)
        Command.new(op, tokens[1], nil, tokens[2]? || "", tokens[3]?, limit)
      when "INDEXSTART"
        tokens = line.split(" ")
        raise ProtocolError.new("missing index") if tokens.size < 2
        raise ProtocolError.new("missing JSON field") if tokens.size < 3
        raise ProtocolError.new("too many arguments") if tokens.size > 3
        Command.new(op, tokens[1], tokens[2], "", nil, -1)
      when "INDEXSTATUS", "INDEXBUILD"
        tokens = line.split(" ")
        raise ProtocolError.new("missing index") if tokens.size < 2
        raise ProtocolError.new("too many arguments") if tokens.size > 2
        Command.new(op, tokens[1], nil, "", nil, -1)
      when "STATS", "PING", "FLUSH", "COMPACT", "SHUTDOWN"
        Command.new(op, "", nil, "", nil, -1)
      else
        raise ProtocolError.new("unknown command: #{op}")
      end
    end

    private def execute(command : Command) : Response
      case command.op
      when "PUT"
        @db.put(command.key, command.value.not_nil!)
        Response.new("OK", nil)
      when "GET"
        if value = @db.get(command.key)
          Response.new("VALUE #{value}", nil)
        else
          Response.new("NOT_FOUND", nil)
        end
      when "DEL", "DELETE"
        @db.delete(command.key)
        Response.new("OK", nil)
      when "STATS"
        Response.new("STATS #{@db.stats.to_json}", nil)
      when "PING"
        Response.new("PONG", nil)
      when "FLUSH"
        @db.flush
        Response.new("OK", nil)
      when "COMPACT"
        @db.compact
        Response.new("OK", nil)
      when "INDEXSTART"
        Response.new(index_status_json(@db.start_json_index(command.key, command.value.not_nil!)), nil)
      when "INDEXSTATUS"
        status = @db.index_build_status(command.key)
        raise InvalidIndexError.new("unknown index: #{command.key}") unless status
        Response.new(index_status_json(status.not_nil!), nil)
      when "INDEXBUILD"
        status = @db.build_index(command.key)
        if status.ready?
          Response.new(index_status_json(status), nil)
        else
          Response.new(index_status_json(status), 2)
        end
      when "SHUTDOWN"
        stop
        Response.new("BYE", nil)
      else
        raise ProtocolError.new("unknown command")
      end
    end

    private def index_status_json(status : DB::IndexBuildStatus) : String
      io = IO::Memory.new
      status.to_json(io)
      io.to_s
    end

    # Streams a primary-key scan as one ROW line per live pair, then END.
    # The iterator owns a snapshot, so writes after the command starts do not
    # change the result. A limit stops the iterator before the next row.
    private def stream_scan(client : TCPSocket, command : Command) : Nil
      iter = if command.op == "SCANPREFIX"
               @db.scan_prefix_iter(command.start, command.limit)
             else
               @db.scan_iter(command.start, command.finish, command.limit)
             end
      begin
        while pair = iter.next?
          client << "ROW #{pair[0]} #{pair[1]}\n"
          client.flush
        end
        client << "END\n"
        client.flush
      ensure
        iter.close
      end
    end

    # Streams a query result as one ROW line per primary key, then END.
    #
    # The server never materializes the result. Each row is flushed as the
    # iterator produces it, so a large result keeps a small memory footprint.
    private def stream_index_query(client : TCPSocket, command : Command) : Nil
      iter = if command.op == "QUERY"
               @db.query_iter(command.key, command.value.not_nil!, command.limit)
             else
               @db.query_range_iter(command.key, command.start, command.finish, command.limit)
             end
      begin
        while key = iter.next?
          client << "ROW #{key}\n"
          client.flush
        end
        client << "END\n"
      ensure
        iter.close
      end
    end

    private def parse_limit(value : String?) : Int32
      return -1 unless value
      limit = value.to_i?
      raise ProtocolError.new("limit must be an integer") unless limit
      raise ProtocolError.new("limit must not be less than -1") if limit < -1
      limit
    end

    # Parses an optional trailing limit without breaking index keys that contain spaces.
    private def parse_query_key_and_limit(value : String) : Tuple(String, Int32)
      tokens = value.split(" ")
      return {value, -1} if tokens.size < 2

      candidate = tokens.last
      limit = candidate.to_i?
      return {value, -1} unless limit

      key = tokens[0, tokens.size - 1].join(" ")
      raise ProtocolError.new("missing index key") if key.empty?
      {key, parse_limit(candidate)}
    end
  end
end
