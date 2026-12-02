require "json"

module Cinderstore
  # The durable catalog of table files.
  #
  # The manifest stores the sequence counter, the next file id, and the
  # tables grouped by level. It is rewritten atomically through a temp file
  # and a rename.
  class Manifest
    # Durable progress for a resumable JSON index build.
    class IndexBuildInfo
      include JSON::Serializable

      property processed : Int64 = 0_i64
      property last_key : String = ""
      property complete : Bool = false

      def initialize
      end
    end

    # A JSON index definition that can be restored after a restart.
    class IndexInfo
      include JSON::Serializable

      property name : String = ""
      property field : String = ""
      property build : IndexBuildInfo? = nil

      def initialize
      end

      def initialize(@name : String, @field : String, @build : IndexBuildInfo? = nil)
      end
    end

    # A table reference as recorded in the manifest.
    class TableInfo
      include JSON::Serializable
      property id : Int64 = 0_i64
      property first : String = ""
      property last : String = ""
      property count : Int64 = 0_i64
      property index_count : Int64 = 0_i64

      def initialize
      end

      def initialize(@id : Int64, @first : String, @last : String, @count : Int64,
                     @index_count : Int64 = 0_i64)
      end
    end

    # Durable state for a resumable full compaction.
    class CompactionInfo
      include JSON::Serializable

      property input_ids : Array(Int64) = [] of Int64
      property output_ids : Array(Int64) = [] of Int64
      property last_key : String = ""
      property finished : Bool = false

      def initialize
      end

      def initialize(@input_ids : Array(Int64))
      end
    end

    # Durable state for a resumable level-to-level compaction.
    class LevelCompactionInfo
      include JSON::Serializable

      property source_level : Int32 = 0
      property target_level : Int32 = 1
      property source_table_ids : Array(Int64) = [] of Int64
      property overlap_table_ids : Array(Int64) = [] of Int64
      property input_ids : Array(Int64) = [] of Int64
      property output_ids : Array(Int64) = [] of Int64
      property last_key : String = ""
      property finished : Bool = false
      property drop_tombstones : Bool = false

      def initialize
      end

      def initialize(@source_level : Int32, @target_level : Int32,
                     @source_table_ids : Array(Int64), @overlap_table_ids : Array(Int64),
                     @drop_tombstones : Bool)
        @input_ids = source_table_ids + overlap_table_ids
      end
    end

    include JSON::Serializable

    property seq : Int64 = 0_i64
    property next_id : Int64 = 1_i64
    property levels : Array(Array(TableInfo)) = [[] of TableInfo]
    property indexes : Array(IndexInfo) = [] of IndexInfo
    property compaction : CompactionInfo? = nil
    property level_compaction : LevelCompactionInfo? = nil

    def initialize
    end

    # Loads the manifest, or returns a fresh one when absent.
    def self.load(path : String) : Manifest
      File.exists?(path) ? Manifest.from_json(File.read(path)) : Manifest.new
    end

    # Writes the manifest atomically.
    def save(path : String) : Nil
      tmp = "#{path}.tmp"
      File.write(tmp, to_json)
      File.rename(tmp, path)
    end
  end
end
