#!/usr/bin/env ruby
# frozen_string_literal: true

# 从 Seed(固定基准日 2026-12-03) 导出 data/station_seed.json,
# 供 HTTP 服务 --data 加载和 JSON 台账测试使用。
# 运行: ruby script/export_seed.rb
require_relative "../lib/gas_cylinder_fill"
require "json"
require "date"

now = Date.new(2026, 12, 3)
station = GasCylinderFill::Seed.build_station(now: now)

data = {
  station: {
    name: station.name,
    generated_for_date: now.to_s,
    rules: GasCylinderFill::Regulation::RULES_SOURCE
  },
  connectors: station.connectors.map do |c|
    { id: c.id, name: c.name, profile: c.interface_key.to_s, interface_code: c.interface_code }
  end,
  cylinders: station.repository.all.map do |c|
    {
      stamped_code: c.stamped_code,
      category: c.category.to_s,
      registered_medium_key: c.registered_medium_key.to_s,
      manufactured_date: c.manufactured_date.to_s,
      manufactured_year: c.manufactured_year,
      last_inspection_date: c.last_inspection_date&.to_s,
      volume_l: c.volume_l,
      tare_weight_kg: c.tare_weight_kg,
      working_pressure_mpa: c.working_pressure_mpa,
      valve_interface_key: c.valve_interface_key.to_s,
      last_fill_medium_key: c.last_fill_medium_key&.to_s,
      current_medium_key: c.current_medium_key&.to_s,
      safety_assessment_extension_years: c.safety_assessment_extension_years,
      assessment_date: c.assessment_date&.to_s,
      first_fill_after_inspection: c.first_fill_after_inspection,
      owner: c.owner,
      remark: c.remark
    }.compact
  end
}

out_path = File.expand_path("../data/station_seed.json", __dir__)
File.write(out_path, JSON.pretty_generate(data), encoding: "utf-8")
puts "已写出 #{out_path}: #{data[:cylinders].size} 只钢瓶, #{data[:connectors].size} 个接头"
