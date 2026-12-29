require "./spec_helper"
require "socket"

private def wait_for_wire_index_server(server : Cinderstore::Server, timeout : Time::Span = 5.seconds) : Nil
  deadline = Time.instant + timeout
  until server.ready?
    raise "server did not start in time" if Time.instant >= deadline
    sleep 10.milliseconds
  end
end

private def with_wire_index_server(db : Cinderstore::DB, &)
  server = Cinderstore::Server.new(db, "127.0.0.1", 0)
  spawn { server.run }
  wait_for_wire_index_server(server)
  begin
    yield server
  ensure
    server.stop
    sleep 10.milliseconds
  end
end

private def wire_index_command(socket : TCPSocket, command : String) : String
  socket << command << "\n"
  socket.flush
  socket.gets.not_nil!
end

private def wire_index_rows(socket : TCPSocket) : Array(String)
  rows = [] of String
  while line = socket.gets
    break if line == "END"
    rows << line
  end
  rows
end

private def wire_index_status(response : String) : Hash(String, JSON::Any)
  JSON.parse(response).as_h
end

describe "Cinderstore wire index builds" do
  it "starts, reports, and advances a build with query gating" do
    config = Cinderstore::SpecHelpers.fast_config
    config.index_build_batch_size = 2
    Cinderstore::SpecHelpers.with_db("wire-index-build", config) do |db, _path|
      %w[a b c d].each_with_index do |key, index|
        db.put(key, %({"kind":"kind-#{index % 2}"}))
      end
      db.flush

      with_wire_index_server(db) do |server|
        socket = TCPSocket.new("127.0.0.1", server.port)

        started = wire_index_status(wire_index_command(socket, "INDEXSTART by-kind kind"))
        started["state"].as_s.should eq("building")
        started["processed"].as_i64.should eq(0_i64)
        started["ready"].as_bool.should be_false

        reported = wire_index_status(wire_index_command(socket, "INDEXSTATUS by-kind"))
        reported.should eq(started)

        pending = wire_index_command(socket, "INDEXBUILD by-kind")
        pending.should start_with("ERR 2 ")
        partial = wire_index_status(pending.sub("ERR 2 ", ""))
        partial["processed"].as_i64.should eq(2_i64)
        partial["ready"].as_bool.should be_false

        wire_index_command(socket, "QUERY by-kind kind-0").should eq("ERR index is still building: by-kind")

        ready = false
        3.times do
          response = wire_index_command(socket, "INDEXBUILD by-kind")
          if response.starts_with?("ERR 2 ")
            wire_index_status(response.sub("ERR 2 ", ""))["ready"].as_bool.should be_false
          else
            final = wire_index_status(response)
            final["processed"].as_i64.should eq(4_i64)
            final["ready"].as_bool.should be_true
            ready = true
            break
          end
        end
        ready.should be_true

        socket << "QUERY by-kind kind-0\n"
        socket.flush
        wire_index_rows(socket).should eq(["ROW a", "ROW c"])
        socket.close
      end
    end
  end

  it "resumes after restart and indexes a write between wire slices" do
    config = Cinderstore::SpecHelpers.fast_config
    config.index_build_batch_size = 2
    Cinderstore::SpecHelpers.with_db_path("wire-index-restart") do |path|
      db = Cinderstore::DB.new(path, config)
      %w[a b c d].each_with_index do |key, index|
        db.put(key, %({"kind":"#{index.even? ? "red" : "blue"}"}))
      end
      db.flush

      with_wire_index_server(db) do |server|
        socket = TCPSocket.new("127.0.0.1", server.port)
        wire_index_command(socket, "INDEXSTART by-kind kind").should contain(%("state":"building"))
        wire_index_command(socket, "INDEXBUILD by-kind").should start_with("ERR 2 ")
        socket.close
      end
      db.close

      db = Cinderstore::DB.new(path, config)
      with_wire_index_server(db) do |server|
        socket = TCPSocket.new("127.0.0.1", server.port)
        resumed = wire_index_status(wire_index_command(socket, "INDEXSTATUS by-kind"))
        resumed["processed"].as_i64.should eq(2_i64)
        resumed["state"].as_s.should eq("building")

        wire_index_command(socket, "PUT z {\"kind\":\"red\"}").should eq("OK")
        3.times do
          response = wire_index_command(socket, "INDEXBUILD by-kind")
          break unless response.starts_with?("ERR 2 ")
        end

        ready = wire_index_status(wire_index_command(socket, "INDEXSTATUS by-kind"))
        ready["ready"].as_bool.should be_true

        socket << "QUERY by-kind red\n"
        socket.flush
        wire_index_rows(socket).should eq(["ROW a", "ROW c", "ROW z"])
        socket.close
      end
      db.close
    end
  end
end
