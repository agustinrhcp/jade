module Saw
  extend Jade::Port

  task :cut do |t, grams|
    t.ok(Blade.cut(grams))
  rescue Blade::Dry => e
    t.err(e.message)
  end
end
