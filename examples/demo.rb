#!/usr/bin/env ruby
# frozen_string_literal: true

# 端到端规则演示: 直接运行 `ruby examples/demo.rb`
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))

require "gas_cylinder_fill"

ok = GasCylinderFill::Demo.run
exit(ok ? 0 : 1)
