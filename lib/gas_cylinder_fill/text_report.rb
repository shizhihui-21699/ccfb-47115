# frozen_string_literal: true

module GasCylinderFill
  # 把检查报告/充装记录渲染成终端可读的中文文本。
  module TextReport
    module_function

    ICON = { allow: "✅ 放行充装", needs_purge: "🟡 需先置换处置", reject: "⛔ 拒充" }.freeze

    def render_inspection(report)
      lines = []
      lines << "=" * 72
      lines << "充装前检查报告  钢瓶#{report.cylinder.stamped_code}  " \
               "介质:#{report.request.medium_key}  环境温度:#{report.request.ambient_temp_c}℃"
      lines << "检查时间:#{report.checked_at.strftime("%Y-%m-%d %H:%M:%S")}  结论:#{ICON[report.decision]}"
      lines << "-" * 72
      report.findings.each do |f|
        tag = { reject: "[拒充]", action: "[处置]", info: "[信息]" }.fetch(f.severity)
        lines << "#{tag} #{f.code}"
        lines << "       #{f.message}"
      end
      if report.fill_limit
        l = report.fill_limit
        lines << "-" * 72
        lines << "充装量计算: 容积#{l.volume_l}L × 规程系数#{l.coefficient_kg_per_l}kg/L " \
                 "= 系数上限#{l.cap_by_coefficient_kg}kg"
        if l.cap_by_density_kg
          lines << "密度校核: 60℃液体密度#{l.density_at_max_temp_kg_per_l}kg/L × 97% " \
                   "= 系数#{l.coefficient_by_density_kg_per_l}kg/L, 密度上限#{l.cap_by_density_kg}kg"
        end
        lines << "法定上限取严: #{l.legal_cap_kg}kg; 高温修正因子#{l.temperature_factor} " \
                 "#{l.temperature_applied ? "(已下修)" : "(未触发)"}"
        lines << "=> 本次允许最大充装量: #{l.corrected_limit_kg}kg"
      end
      lines << "=" * 72
      lines.join("\n")
    end

    def render_fill(record)
      lines = []
      lines << "-" * 72
      lines << "充装记录 #{record.id}  钢瓶#{record.cylinder_code}  介质:#{record.medium_key}  状态:#{record.status}"
      if record.net_kg
        lines << "称重: 毛重#{record.gross_weight_kg}kg 皮重#{record.tare_weight_kg}kg " \
                 "净重#{record.net_kg}kg / 上限#{record.limit_kg}kg / 累计倒出#{record.drained_kg}kg"
      end
      if record.pressure_at_20c_mpa
        lines << "压力: 实测#{record.measured_pressure_mpa}MPa -> 20℃换算#{record.pressure_at_20c_mpa}MPa " \
                 "/ WP#{record.working_pressure_mpa}MPa"
      end
      record.events.each { |e| lines << "  · #{e[:at]} #{e[:type]}: #{e[:detail]}" }
      lines << "-" * 72
      lines.join("\n")
    end
  end
end
