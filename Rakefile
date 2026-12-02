# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs = ["lib", "test"]
  t.test_files = FileList["test/*_test.rb"]
  t.warning = false
end

task default: :test

desc "跑端到端规则演示"
task :demo do
  ruby = RbConfig.ruby
  system(ruby, "examples/demo.rb")
end

desc "启动 HTTP 检查服务 (端口可用 PORT 覆盖)"
task :serve do
  port = ENV["PORT"] || "9292"
  exec(RbConfig.ruby, "bin/fill_station", "serve", "--port", port)
end
