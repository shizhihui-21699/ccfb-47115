# frozen_string_literal: true

require "date"

module GasCylinderFill
  # 端到端演示: 用种子站场把题目里的每条规则都跑一遍, 并内置断言。
  # 直接运行: ruby examples/demo.rb
  module Demo
    module_function

    def run(out: $stdout, now: Date.today)
      station = Seed.build_station(now: now)
      service = FillingService.new(station: station, clock: -> { now })
      results = []

      check = lambda do |name, ok, detail = ""|
        results << { name: name, ok: ok, detail: detail }
        out.puts "#{ok ? "[PASS]" : "[FAIL]"} #{name}#{detail.empty? ? "" : " —— #{detail}"}"
        ok
      end

      out.puts "=" * 78
      out.puts "液化气和工业气体充装站 · 充装前检查服务 端到端演示"
      out.puts "规则依据: #{Regulation::RULES_SOURCE}"
      out.puts "演示基准日期: #{now}"
      out.puts "=" * 78

      # ---------- S1 合格LPG, 38℃高温, 称重充装 ----------
      req1 = FillRequest.new(cylinder_code: "YSP355-22-0101", medium_key: :lpg,
                             ambient_temp_c: 38, connector_id: "CN-LPG-M22L", operator: "王充装")
      report1 = service.pre_fill_check(req1)
      out.puts TextReport.render_inspection(report1)
      check.call("S1 合格LPG高温检查放行", report1.allowed?,
                 "decision=#{report1.decision}, 修正上限=#{report1.fill_limit.corrected_limit_kg}kg")
      fill1 = service.fill!(req1, gross_weight_kg: 31.0, id: "DEMO-FILL-01", operator: "王充装")
      check.call("S1 净重14.5kg在38℃修正上限内", fill1.status == :ok,
                 "net=#{fill1.net_kg} limit=#{fill1.limit_kg} status=#{fill1.status}")
      service.release_fill!(fill1.id)
      check.call("S1 复检合格记录放行出站", fill1.status == :released, "status=#{fill1.status}")

      # ---------- S2 LPG超期未检 ----------
      req2 = FillRequest.new(cylinder_code: "YSP355-19-0303", medium_key: :lpg,
                             ambient_temp_c: 25, connector_id: "CN-LPG-M22L", operator: "王充装")
      report2 = service.pre_fill_check(req2)
      out.puts TextReport.render_inspection(report2)
      check.call("S2 超期LPG拒充(INSPECTION_OVERDUE)", report2.rejected? && report2.reject_codes.include?("INSPECTION_OVERDUE"),
                 "codes=#{report2.reject_codes.join(",")}")
      blocked2 = false
      begin
        service.fill!(req2, gross_weight_kg: 31.0)
      rescue FillBlockedError
        blocked2 = true
      end
      check.call("S2 绕过检查直接fill!也被拦截", blocked2)

      # ---------- S3 LPG到报废年限 ----------
      req3 = FillRequest.new(cylinder_code: "YSP355-17-0202", medium_key: :lpg,
                             ambient_temp_c: 25, connector_id: "CN-LPG-M22L")
      report3 = service.pre_fill_check(req3)
      check.call("S3 2017年LPG瓶到8年报废年限拒充",
                 report3.rejected? && report3.reject_codes.include?("CYLINDER_SCRAPPED"),
                 "codes=#{report3.reject_codes.join(",")}")

      # ---------- S4 安全评估延长到12年的LPG大瓶 ----------
      req4 = FillRequest.new(cylinder_code: "YSP118-15-0404", medium_key: :lpg,
                             ambient_temp_c: 25, connector_id: "CN-LPG-M22L", operator: "赵充装")
      report4 = service.pre_fill_check(req4)
      check.call("S4 安全评估延长的LPG瓶(有效年限12)放行", report4.allowed?,
                 "decision=#{report4.decision} limit=#{report4.fill_limit.corrected_limit_kg}kg")
      fill4 = service.fill!(req4, gross_weight_kg: 95.0, id: "DEMO-FILL-04")
      service.release_fill!(fill4.id)
      check.call("S4 YSP118充装净重49.0kg(上限49.56)放行",
                 fill4.status == :released && fill4.net_kg == 49.0, "net=#{fill4.net_kg}")

      # ---------- S5 氧气瓶到20年报废 ----------
      req5 = FillRequest.new(cylinder_code: "O2-40L-05-0808", medium_key: :oxygen,
                             ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      report5 = service.pre_fill_check(req5)
      check.call("S5 2005年氧气瓶到20年报废拒充",
                 report5.rejected? && report5.reject_codes.include?("CYLINDER_SCRAPPED"),
                 "codes=#{report5.reject_codes.join(",")}")

      # ---------- S6 氧气瓶超期 ----------
      req6 = FillRequest.new(cylinder_code: "O2-40L-19-0707", medium_key: :oxygen,
                             ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      report6 = service.pre_fill_check(req6)
      check.call("S6 氧气瓶按3年周期超期拒充",
                 report6.rejected? && report6.reject_codes.include?("INSPECTION_OVERDUE"),
                 "codes=#{report6.reject_codes.join(",")}")

      # ---------- S7 接口绝不能混充 ----------
      req7a = FillRequest.new(cylinder_code: "O2-40L-21-0606", medium_key: :oxygen,
                              ambient_temp_c: 20, connector_id: "CN-LPG-M22L")
      report7a = service.pre_fill_check(req7a)
      check.call("S7a 氧气瓶接LPG左旋M22接头被拒",
                 report7a.rejected? && report7a.reject_codes.include?("CONNECTOR_INTERFACE_MISMATCH") &&
                   report7a.reject_codes.include?("GAS_FAMILY_INTERFACE_CONFLICT"),
                 "codes=#{report7a.reject_codes.join(",")}")

      req7b = FillRequest.new(cylinder_code: "YSP355-22-0101", medium_key: :lpg,
                              ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      report7b = service.pre_fill_check(req7b)
      check.call("S7b LPG瓶接氧气右旋G5/8接头被拒",
                 report7b.rejected? && report7b.reject_codes.include?("CONNECTOR_INTERFACE_MISMATCH") &&
                   report7b.reject_codes.include?("GAS_FAMILY_INTERFACE_CONFLICT"),
                 "codes=#{report7b.reject_codes.join(",")}")

      req7c = FillRequest.new(cylinder_code: "YSP355-22-0101", medium_key: :oxygen,
                              ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      report7c = service.pre_fill_check(req7c)
      check.call("S7c LPG钢瓶申请充氧气(介质专用+接口)双重拒充",
                 report7c.rejected? && report7c.reject_codes.include?("MEDIUM_NOT_AUTHORIZED") &&
                   report7c.reject_codes.include?("VALVE_INTERFACE_NOT_ALLOWED"),
                 "codes=#{report7c.reject_codes.join(",")}")

      # ---------- S8 上次别的介质 -> 先置换 -> 复检放行 ----------
      req8 = FillRequest.new(cylinder_code: "YSP355-20-0505", medium_key: :lpg,
                             ambient_temp_c: 25, connector_id: "CN-LPG-M22L", operator: "周充装")
      report8a = service.pre_fill_check(req8)
      out.puts TextReport.render_inspection(report8a)
      check.call("S8 上次充丙烷的瓶申请LPG -> 要求置换(needs_purge)",
                 report8a.needs_purge? && report8a.action_codes.include?("PURGE_REQUIRED"),
                 "decision=#{report8a.decision}")
      blocked8 = false
      begin
        service.fill!(req8, net_weight_kg: 14.8)
      rescue FillBlockedError
        blocked8 = true
      end
      check.call("S8 置换前fill!被拦截", blocked8)

      purge8 = service.record_purge!(
        cylinder_code: "YSP355-20-0505", target_medium_key: :lpg, method: :inert_gas_sweep,
        operator: "李置换", residual_metric: "combustible_volume_percent",
        residual_value: 0.2, residual_limit: 0.5
      )
      check.call("S8 置换残留分析合格(0.2%<=0.5%)登记成功", purge8.passed)
      report8b = service.pre_fill_check(req8)
      out.puts TextReport.render_inspection(report8b)
      check.call("S8 置换合格后复检放行", report8b.allowed?, "decision=#{report8b.decision}")
      fill8 = service.fill!(req8, gross_weight_kg: 31.0, id: "DEMO-FILL-08", operator: "周充装")
      service.release_fill!(fill8.id)
      check.call("S8 切换介质充装14.8kg并放行", fill8.status == :released && fill8.net_kg == 14.8,
                 "net=#{fill8.net_kg}")

      # 置换不合格必须报错且不产生合格记录
      purge_fail = false
      begin
        service.record_purge!(cylinder_code: "YSP355-23-1212", target_medium_key: :lpg,
                              method: :inert_gas_sweep, residual_metric: "combustible_volume_percent",
                              residual_value: 3.2, residual_limit: 0.5)
      rescue PurgeVerificationError
        purge_fail = true
      end
      check.call("S8b 置换残留超标(3.2%>0.5%)判定不合格", purge_fail)

      # ---------- S9 检验后首次充装未置换 ----------
      req9 = FillRequest.new(cylinder_code: "YSP355-23-1212", medium_key: :lpg,
                             ambient_temp_c: 25, connector_id: "CN-LPG-M22L")
      report9a = service.pre_fill_check(req9)
      check.call("S9 检验后首充可燃瓶要求置换",
                 report9a.needs_purge? && report9a.findings.any? { |f| f.code == "PURGE_REQUIRED" && f.message.include?("检验后首次充装") },
                 "decision=#{report9a.decision}")
      service.record_purge!(cylinder_code: "YSP355-23-1212", target_medium_key: :lpg,
                            method: :vacuum, operator: "李置换", passed: true, note: "抽真空至-0.08MPa")
      report9b = service.pre_fill_check(req9)
      check.call("S9 抽真空记录后放行", report9b.allowed?, "decision=#{report9b.decision}")

      # ---------- S10 充装后超装 -> 倒出 -> 复检 -> 放行 ----------
      req10 = FillRequest.new(cylinder_code: "YSP355-22-9999", medium_key: :lpg,
                               ambient_temp_c: 40, connector_id: "CN-LPG-M22L", operator: "王充装")
      report10 = service.pre_fill_check(req10)
      check.call("S10 40℃高温修正上限低于常温",
                 report10.allowed? && report10.fill_limit.corrected_limit_kg < 14.91,
                 "修正上限=#{report10.fill_limit.corrected_limit_kg}kg(法定14.91)")
      fill10 = service.fill!(req10, gross_weight_kg: 31.7, id: "DEMO-FILL-10", operator: "王充装")
      out.puts TextReport.render_fill(fill10)
      check.call("S10 称重净重15.2kg判定超装", fill10.overfilled? && fill10.net_kg == 15.2,
                 "net=#{fill10.net_kg} limit=#{fill10.limit_kg} status=#{fill10.status}")
      release_blocked = false
      begin
        service.release_fill!(fill10.id)
      rescue ReleaseBlockedError
        release_blocked = true
      end
      check.call("S10 超装瓶禁止出站", release_blocked)
      service.drain_excess!(fill10.id, operator: "孙倒罐")
      out.puts TextReport.render_fill(fill10)
      check.call("S10 倒出超装后复检合格(corrected)", fill10.status == :corrected && fill10.net_kg <= fill10.limit_kg + 0.005,
                 "net=#{fill10.net_kg} drained=#{fill10.drained_kg} status=#{fill10.status}")
      service.release_fill!(fill10.id)
      check.call("S10 处置完成后放行", fill10.status == :released)

      # ---------- S11 乙炔专用夹箍接口 ----------
      req11 = FillRequest.new(cylinder_code: "C2H2-40L-22-1111", medium_key: :acetylene,
                              ambient_temp_c: 20, connector_id: "CN-ACET-CLAMP")
      report11 = service.pre_fill_check(req11)
      check.call("S11 乙炔瓶夹箍接口匹配放行", report11.allowed?,
                 "decision=#{report11.decision} codes=#{report11.findings.map(&:code).join(",")}")
      req11b = FillRequest.new(cylinder_code: "C2H2-40L-22-1111", medium_key: :acetylene,
                               ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      report11b = service.pre_fill_check(req11b)
      check.call("S11b 乙炔夹箍瓶接氧气螺纹接头被拒",
                 report11b.rejected? && report11b.reject_codes.include?("CONNECTOR_INTERFACE_MISMATCH"),
                 "codes=#{report11b.reject_codes.join(",")}")

      # ---------- S12 压缩气体压力温度换算 ----------
      req12 = FillRequest.new(cylinder_code: "O2-40L-21-0606", medium_key: :oxygen,
                              ambient_temp_c: 40, connector_id: "CN-O2-G58R")
      fill12bad = service.fill!(req12, fill_pressure_mpa: 16.5, id: "DEMO-FILL-12A")
      check.call("S12 40℃实测16.5MPa换算20℃超WP15 -> overpressure",
                 fill12bad.overpressure? && fill12bad.pressure_at_20c_mpa > 15.0,
                 "P20=#{fill12bad.pressure_at_20c_mpa}MPa status=#{fill12bad.status}")
      req12cold = FillRequest.new(cylinder_code: "O2-40L-21-0606", medium_key: :oxygen,
                                   ambient_temp_c: 20, connector_id: "CN-O2-G58R")
      fill12ok = service.fill!(req12cold, fill_pressure_mpa: 15.0, id: "DEMO-FILL-12B")
      service.release_fill!(fill12ok.id)
      check.call("S12 20℃充至15MPa正好等于WP放行",
                 fill12ok.status == :released && fill12ok.pressure_at_20c_mpa == 15.0,
                 "P20=#{fill12ok.pressure_at_20c_mpa}")

      # 汇总
      passed = results.count { |r| r[:ok] }
      out.puts "=" * 78
      out.puts "演示场景汇总: #{passed}/#{results.size} 符合预期"
      if passed == results.size
        out.puts "全部规则链路验证通过: 检验周期/报废年限/介质专用/接口防混/置换/温度修正/超装倒出/放行闸门"
      else
        out.puts "存在不符合预期的场景, 见上方 [FAIL]"
      end
      out.puts "=" * 78
      passed == results.size
    end
  end
end
