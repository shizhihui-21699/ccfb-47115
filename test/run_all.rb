#!/usr/bin/env ruby
# frozen_string_literal: true

# 一次性跑完全部 minitest 用例: ruby test/run_all.rb
require "minitest/autorun"

Dir[File.expand_path("*_test.rb", __dir__)].sort.each do |file|
  require file
end
