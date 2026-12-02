require "./spec_helper"

private def leveled_budget_config(budget : Int32 = 3) : Cinderstore::DB::Config
  config = Cinderstore::SpecHelpers.fast_config
  config.l0_compact_threshold = 2
  config.memtable_limit = 2_000
  config.level_ratio = 2.0
  config.max_levels = 4
  config.compact_on_flush = false
  config.level_compaction_work_budget = budget
  config
end

private def seed_level_budget_db(path : String, config : Cinderstore::DB::Config) : Cinderstore::DB
  db = Cinderstore::DB.new(path, config)
  db.put("a", "1")
  db.put("b", "2")
  db.flush
  db.put("c", "3")
  db.put("d", "4")
  db.flush
  db.stats.l0.should eq(2)
  db
end

describe "Cinderstore level compaction budgets" do
  it "bounds a slice and resumes it after restart" do
    config = leveled_budget_config(2)
    Cinderstore::SpecHelpers.with_db_path("level-budget-restart") do |path|
      db = seed_level_budget_db(path, config)
      db.compact_levels.should be_true
      db.level_compaction_pending?.should be_true
      db.get("a").should eq("1")
      db.close

      slices = 1
      loop do
        db = Cinderstore::DB.new(path, config)
        break unless db.level_compaction_pending?
        db.compact_levels
        slices += 1
        db.close
      end

      db = Cinderstore::DB.new(path, config)
      while db.stats.l0 >= config.l0_compact_threshold
        db.compact_levels
      end
      slices.should be > 1
      db.stats.l0.should eq(0)
      db.scan.map { |key, value| {key, value} }.should eq([
        {"a", "1"},
        {"b", "2"},
        {"c", "3"},
        {"d", "4"},
      ])
      db.close
    end
  end

  it "matches uninterrupted level compaction, including tombstones" do
    budgeted_config = leveled_budget_config(2)
    full_config = leveled_budget_config(0)
    Cinderstore::SpecHelpers.with_db_path("level-budget-compare") do |budgeted_path|
      Cinderstore::SpecHelpers.with_db_path("level-full-compare") do |full_path|
        budgeted = seed_level_workload(budgeted_path, budgeted_config)
        uninterrupted = seed_level_workload(full_path, full_config)
        compact_levels_until_done(uninterrupted)
        expected_rows = uninterrupted.scan.map { |key, value| {key, value} }
        expected_l0 = uninterrupted.stats.l0
        uninterrupted.close

        budgeted.compact_levels
        budgeted.close
        loop do
          budgeted = Cinderstore::DB.new(budgeted_path, budgeted_config)
          break unless budgeted.level_compaction_pending?
          budgeted.compact_levels
          budgeted.close
        end
        budgeted = Cinderstore::DB.new(budgeted_path, budgeted_config)
        compact_levels_until_done(budgeted)

        budgeted.scan.map { |key, value| {key, value} }.should eq(expected_rows)
        budgeted.get("deleted").should be_nil
        budgeted.stats.l0.should eq(expected_l0)
        budgeted.close
      end
    end
  end
end

private def seed_level_workload(path : String, config : Cinderstore::DB::Config) : Cinderstore::DB
  db = Cinderstore::DB.new(path, config)
  db.put("deleted", "old")
  db.put("keep", "same")
  db.flush
  db.put("updated", "old")
  db.put("fresh", "value")
  db.flush
  db.delete("deleted")
  db.put("updated", "new")
  db.flush
  db
end

private def compact_levels_until_done(db : Cinderstore::DB) : Nil
  32.times do
    break unless db.compact_levels
  end
end
