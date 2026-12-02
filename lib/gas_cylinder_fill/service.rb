# frozen_string_literal: true

require "date"
require "time"

module GasCylinderFill
  # 充装前检查服务。
  #
  # 检查顺序(任一致命问题都拒充; 置换类问题先处置再复检):
  #   1. 钢瓶台账/钢印编号
  #   2. 报废年限(表3-5, 含安全评估延长上限)
  #   3. 定期检验有效期(表9-1, 按介质周期)
  #   4. 介质专用与钢印/登记标志一致(不得混装)
  #   5. 瓶阀接口与充装接头防错装(GB 15383 / GB 7512)
  #   6. 附件/外观/余压/油脂等现场项(8.6.3.2)
  #   7. 上次介质不同或检验后首充 -> 置换/抽真空验证
  #   8. 液化气体计算温度修正后的最大充装量
  #
  # 充装后逐瓶复检称重, 超装记录为 overfilled, 必须倒出处置并复检合格才放行
  # (TSG 23-2021 8.6.5.1)。
  class FillingService
    attr_reader :station, :catalog, :tolerance_kg, :clock, :sequence

    def initialize(station:, clock: -> { Date.today }, catalog: MediaCatalog.default,
                   weighing_tolerance_kg: 0.005)
      @station = station
      @clock = clock
      @catalog = catalog
      @tolerance_kg = weighing_tolerance_kg.to_f
      @sequence = 0
    end

    def today
      value = @clock.call
      value.is_a?(Date) ? value : Date.parse(value.to_s)
    end

    # 充装前检查, 返回 InspectionReport(不产生充装记录)。
    def pre_fill_check(request)
      cylinder = station.repository.find(request.cylinder_code)
      medium = catalog.get(request.medium_key)
      findings = []

      findings.concat(check_retirement(cylinder))
      findings << check_inspection(cylinder, medium)
      findings.concat(check_medium_authorization(cylinder, medium))
      findings.concat(check_physical_items(request))
      findings.concat(check_interfaces(cylinder, medium, request))
      findings.concat(check_purge_requirement(cylinder, medium))

      fill_limit =
        if medium.liquefied?
          if cylinder.volume_l
            limit = FillCalculator.liquefied(cylinder, medium, request.ambient_temp_c)
            findings << Finding.new(
              code: "FILL_LIMIT_CALCULATED", severity: :info,
              message: fill_limit_message(medium, cylinder, request, limit),
              details: limit.to_h
            )
            limit
          else
            findings << Finding.new(
              code: "CYLINDER_VOLUME_MISSING", severity: :reject,
              message: "#{medium.name}气瓶缺少公称容积, 无法按规程充装系数计算最大充装量, 先补全钢印/台账数据"
            )
            nil
          end
        else
          findings << Finding.new(
            code: "PRESSURE_FILL_RULE", severity: :info,
            message: "#{medium.name}为压缩/溶解气体, 按压力控制: 充装后换算到20℃的压力不得超过" \
                     "公称工作压力#{cylinder.working_pressure_mpa}MPa(TSG 23-2021 8.6.4)"
          )
          nil
        end

      decision = decide(findings)
      InspectionReport.new(
        cylinder: cylinder, request: request, decision: decision,
        findings: findings, fill_limit: fill_limit
      )
    end

    # 登记置换/抽真空记录。残留分析不合格会抛 PurgeVerificationError 且不留合格记录。
    def record_purge!(cylinder_code:, target_medium_key:, method:, operator: nil,
                       residual_metric: nil, residual_value: nil, residual_limit: nil,
                       passed: nil, note: nil, performed_at: Time.now)
      cylinder = station.repository.find(cylinder_code)
      medium = catalog.get(target_medium_key)
      record = PurgeRecord.new(
        cylinder_code: cylinder.stamped_code, target_medium_key: medium.key, method: method,
        operator: operator, performed_at: performed_at, residual_metric: residual_metric,
        residual_value: residual_value, residual_limit: residual_limit, passed: passed, note: note
      )
      unless record.passed
        raise PurgeVerificationError,
              "置换残留分析不合格(#{record.residual_metric}=#{record.residual_value} " \
              "限值#{record.residual_limit}), 必须重新置换后再检"
      end
      station.ledger.add_purge(record)
      record
    end

    # 执行充装并立即做充装后复检(称重/压力)。
    # 任何前置检查不通过都会抛 FillBlockedError, 不存在绕过检查的充装入口。
    # weighing 支持:
    #   液化气体: gross_weight_kg(整瓶称毛重, 自动减皮重) 或 net_weight_kg(直接给净重)
    #   压缩气体: fill_pressure_mpa + 温度(取 request.ambient_temp_c)
    def fill!(request, weighing = {}, id: nil, operator: nil,
             gross_weight_kg: nil, net_weight_kg: nil, fill_pressure_mpa: nil)
      # 允许把称重/压力参数直接作为关键字传入, 也允许通过 weighing 哈希传入(HTTP层)
      weighing = weighing.dup
      weighing[:gross_weight_kg] ||= gross_weight_kg if gross_weight_kg
      weighing[:net_weight_kg] ||= net_weight_kg if net_weight_kg
      weighing[:fill_pressure_mpa] ||= fill_pressure_mpa if fill_pressure_mpa
      report = pre_fill_check(request)
      unless report.allowed?
        raise FillBlockedError.new(report)
      end

      cylinder = report.cylinder
      medium = catalog.get(request.medium_key)
      op = operator || request.operator
      fill_id = id || next_fill_id
      record = FillRecord.new(
        id: fill_id, cylinder_code: cylinder.stamped_code, medium_key: medium.key,
        limit_kg: report.fill_limit&.corrected_limit_kg,
        temperature_c: request.ambient_temp_c, tare_weight_kg: cylinder.tare_weight_kg,
        operator: op
      )

      if medium.liquefied?
        if weighing[:gross_weight_kg].nil? && weighing[:net_weight_kg].nil?
          raise ArgumentError, "液化气体充装必须提供称重数据: gross_weight_kg(毛重)或net_weight_kg(净重)"
        end
        net = record.apply_weight!(
          gross_weight_kg: weighing[:gross_weight_kg],
          net_weight_kg: weighing[:net_weight_kg]
        )
        evaluate_weight!(record, report, net)
      else
        pressure = weighing[:fill_pressure_mpa]
        if pressure.nil?
          raise ArgumentError, "压缩气体充装必须提供 fill_pressure_mpa(充装时实测压力, MPa表压)"
        end
        p20 = FillCalculator.pressure_at_reference_temperature(pressure, request.ambient_temp_c)
        record.apply_pressure!(pressure, p20, cylinder.working_pressure_mpa)
        if p20 > cylinder.working_pressure_mpa + 1e-6
          record.status = :overpressure
          record.add_event(:overpressure,
                           "实测#{pressure}MPa@#{request.ambient_temp_c}℃换算20℃为#{p20}MPa, " \
                           "超过公称工作压力#{cylinder.working_pressure_mpa}MPa, 必须泄压处置")
        else
          record.status = :ok
          record.add_event(:pressure_ok,
                            "实测#{pressure}MPa@#{request.ambient_temp_c}℃换算20℃为#{p20}MPa <= " \
                            "WP#{cylinder.working_pressure_mpa}MPa")
        end
      end

      station.ledger.add_fill(record)
      cylinder.mark_filled!(medium.key)
      record
    end

    # 充装后复检称重(站端复检衡器读数)。
    def weigh_fill!(fill_id, gross_weight_kg)
      record = station.ledger.fill(fill_id)
      net = record.apply_weight!(gross_weight_kg: gross_weight_kg)
      if record.limit_kg
        if net > record.limit_kg + tolerance_kg
          record.status = :overfilled
          record.add_event(:reweigh_overfill, "复检毛重#{gross_weight_kg}kg, 净重#{net}kg超上限#{record.limit_kg}kg")
        elsif record.status != :corrected
          record.status = :ok
          record.add_event(:reweigh_ok, "复检净重#{net}kg <= 上限#{record.limit_kg}kg")
        end
      end
      record
    end

    # 超装倒出。drained_kg 省略时倒到温度修正后的上限为止。
    # 对已经 corrected 的记录重复调用(如网络重试)按幂等处理, 直接返回当前记录。
    def drain_excess!(fill_id, drained_kg = nil, operator: nil)
      record = station.ledger.fill(fill_id)
      if record.status == :corrected && drained_kg.nil?
        record.add_event(:drain_idempotent, "记录已处置合格, 重复倒出请求按幂等返回")
        return record
      end
      unless record.overfilled? || record.status == :corrected
        raise OverfillCorrectionError, "记录#{fill_id}不是超装状态(当前#{record.status}), 无需倒出"
      end
      amount = drained_kg || FillCalculator.round3(record.net_kg - record.limit_kg)
      record.add_event(:drain_start, "#{operator || "作业员"}开始倒出超装介质")
      record.apply_drain!(amount)
      if record.net_kg <= record.limit_kg + tolerance_kg
        record.status = :corrected
        record.add_event(:drain_corrected,
                         "倒出#{amount}kg后净重#{record.net_kg}kg <= 上限#{record.limit_kg}kg, 复检合格")
      else
        record.status = :overfilled
        record.add_event(:drain_partial,
                         "倒出#{amount}kg后净重仍有#{record.net_kg}kg > 上限#{record.limit_kg}kg, 继续倒出")
      end
      record
    end

    # 出站放行闸门: 超装/超压未处置的记录一律不放行。
    def release_fill!(fill_id)
      record = station.ledger.fill(fill_id)
      record.release!
      record.add_event(:released, "充装检查与复检合格, 放行出站(记录已上传充装信息平台)")
      record
    end

    private

    def check_retirement(cylinder)
      findings = []
      retirement = cylinder.retirement_date
      if today >= retirement
        findings << Finding.new(
          code: "CYLINDER_SCRAPPED", severity: :reject,
          message: "钢瓶#{cylinder.stamped_code}制造于#{cylinder.manufactured_date}，" \
                   "按#{cylinder.category}品种设计使用年限#{cylinder.effective_design_life_years}年" \
                   "#{cylinder.assessed_extension? ? "(含安全评估延长, 规程上限内)" : ""}，" \
                   "报废日期#{retirement}已到(今天#{today})。超过设计使用年限的气瓶必须报废, 严禁充装",
          details: {
            stamped_code: cylinder.stamped_code, manufactured_date: cylinder.manufactured_date.to_s,
            base_life_years: cylinder.base_design_life_years,
            effective_life_years: cylinder.effective_design_life_years,
            retirement_date: retirement.to_s, today: today.to_s,
            assessment_extension_years: cylinder.safety_assessment_extension_years
          }
        )
      elsif (retirement - today).to_i <= 365
        findings << Finding.new(
          code: "CYLINDER_LIFE_EXPIRING", severity: :info,
          message: "钢瓶#{cylinder.stamped_code}将于#{retirement}达到设计使用年限, 剩余约#{(retirement - today).to_i}天, " \
                   "到期前安排安全评估或报废"
        )
      end
      findings
    end

    def check_inspection(cylinder, medium)
      cycle = medium.inspection_cycle_years
      due = cylinder.inspection_due_date(cycle)
      if cylinder.overdue_for_cycle?(cycle, today)
        overdue_days = (today - due).to_i
        last = cylinder.last_inspection_date || cylinder.manufactured_date
        Finding.new(
          code: "INSPECTION_OVERDUE", severity: :reject,
          message: "#{medium.name}气瓶检验周期为#{cycle}年(TSG 23-2021表9-1)，钢瓶#{cylinder.stamped_code}" \
                   "上次检验/制造基准日为#{last}，下次检验日期#{due}，已超期#{overdue_days}天，严禁充装",
          details: {
            stamped_code: cylinder.stamped_code, medium: medium.key, cycle_years: cycle,
            last_inspection_date: cylinder.last_inspection_date&.to_s,
            due_date: due.to_s, today: today.to_s, overdue_days: overdue_days
          }
        )
      elsif (due - today).to_i <= 30
        Finding.new(
          code: "INSPECTION_DUE_SOON", severity: :info,
          message: "钢瓶#{cylinder.stamped_code}下次检验日期#{due}(周期#{cycle}年)，剩余#{(due - today).to_i}天，" \
                   "应在有效期届满前一个月送检"
        )
      else
        Finding.new(
          code: "INSPECTION_VALID", severity: :info,
          message: "钢瓶#{cylinder.stamped_code}定期检验有效，下次检验日期#{due}(#{medium.name}周期#{cycle}年)"
        )
      end
    end

    def check_medium_authorization(cylinder, medium)
      return [] if cylinder.registered_medium_key == medium.key
      registered =
        begin
          catalog.get(cylinder.registered_medium_key).name
        rescue UnknownMediumError
          cylinder.registered_medium_key.to_s
        end
      [Finding.new(
        code: "MEDIUM_NOT_AUTHORIZED", severity: :reject,
        message: "钢瓶#{cylinder.stamped_code}制造标志/使用登记的充装介质为「#{registered}」，" \
                 "本次申请充装「#{medium.name}」。单一气体气瓶应当专用, 只允许充装与制造标志一致的气体, 不得混装",
        details: {
          stamped_code: cylinder.stamped_code, registered_medium: cylinder.registered_medium_key.to_s,
          requested_medium: medium.key
        }
      )]
    end

    def check_physical_items(request)
      findings = []
      findings << Finding.new(
        code: "APPEARANCE_DAMAGE", severity: :reject,
        message: "钢瓶存在明显外观损伤/变形/异常响声或检验确认需求, 按TSG 23-2021 8.6.3.2(5)先处理否则严禁充装"
      ) unless request.appearance_ok && !request.damage_reported

      findings << Finding.new(
        code: "VALVE_ASSEMBLY_DEFECT", severity: :reject,
        message: "气瓶附件(瓶阀/安全装置/护罩)损坏、不全或不符合规定, 按8.6.3.2(2)严禁充装"
      ) unless request.valve_assembly_ok

      if request.residual_pressure_mpa && request.residual_pressure_mpa <= 0
        findings << Finding.new(
          code: "NO_RESIDUAL_PRESSURE", severity: :reject,
          message: "钢瓶内无剩余压力(实测#{request.residual_pressure_mpa}MPa), 按8.6.3.2(3)严禁充装; " \
                   "无余压瓶应先确认介质并置换/抽真空"
        )
      end

      medium = catalog.get(request.medium_key)
      if medium.grease_free_required && !request.grease_free
        findings << Finding.new(
          code: "GREASE_CONTAMINATION", severity: :reject,
          message: "#{medium.name}属于强助燃/氧化性气体, 气瓶或阀件沾有油脂时遇高压氧可燃爆, " \
                   "按8.6.3.2(6)严禁充装, 必须脱脂处理并检验合格"
        )
      end
      findings
    end

    def check_interfaces(cylinder, medium, request)
      connector = request.connector_id ? station.connector(request.connector_id) : nil
      InterfaceGuard.check(medium, cylinder.valve_interface_key, connector)
    end

    def check_purge_requirement(cylinder, medium)
      findings = []
      reasons = []

      last_medium = cylinder.last_fill_medium_key
      if last_medium && last_medium.to_sym != medium.key
        last_name = medium_name(last_medium)
        reasons << "钢瓶#{cylinder.stamped_code}上次充装的是「#{last_name}」, 本次要充「#{medium.name}」, 介质切换必须先置换"
      end

      if cylinder.first_fill_after_inspection && medium.family == :combustible
        reasons << "该可燃气体瓶定期检验后首次充装, 按TSG 23-2021 8.6.3.2(7)必须经过置换或抽真空处理"
      end

      return findings if reasons.empty?

      purge = station.ledger.latest_purge_for(cylinder.stamped_code, medium.key)
      if purge&.passed
        findings << Finding.new(
          code: "PURGE_VERIFIED", severity: :info,
          message: "已完成#{purge.method_label}置换(记录#{purge.id}" \
                   "#{purge.residual_metric ? ", #{purge.residual_metric}=#{purge.residual_value}≤#{purge.residual_limit}" : ""}), 满足充装前置条件"
        )
      else
        findings << Finding.new(
          code: "PURGE_REQUIRED", severity: :action,
          message: "#{reasons.join("；")}。请先登记置换/抽真空记录并确认残留分析合格, 再重新发起充装前检查",
          details: { cylinder_code: cylinder.stamped_code, target_medium: medium.key,
                     previous_medium: last_medium&.to_s }
        )
      end
      findings
    end

    def medium_name(key)
      catalog.get(key).name
    rescue UnknownMediumError
      key.to_s
    end

    def fill_limit_message(medium, cylinder, request, limit)
      base = "#{medium.name}瓶容积#{cylinder.volume_l}L, 按规程充装系数#{medium.filling_coefficient}" \
             "kg/L计算法定上限#{limit.legal_cap_kg}kg(系数法#{limit.cap_by_coefficient_kg}kg" \
             "#{limit.cap_by_density_kg ? ", 密度97%校核#{limit.cap_by_density_kg}kg, 取严" : ""})"
      if limit.temperature_applied
        base + "; 环境温度#{request.ambient_temp_c}℃高于#{Regulation::TEMP_CORRECTION_START_C}℃, " \
               "按液相膨胀修正因子#{limit.temperature_factor}下修, 允许最大充装量#{limit.corrected_limit_kg}kg"
      else
        base + "; 环境温度#{request.ambient_temp_c}℃无需高温折减, 允许最大充装量#{limit.corrected_limit_kg}kg"
      end
    end

    def decide(findings)
      return :reject if findings.any?(&:reject?)
      return :needs_purge if findings.any?(&:action?)
      :allow
    end

    def next_fill_id
      @sequence += 1
      "F#{Time.now.strftime("%Y%m%d%H%M%S")}-#{format("%04d", @sequence)}"
    end

    def evaluate_weight!(record, report, net)
      limit = record.limit_kg
      if net > limit + tolerance_kg
        record.status = :overfilled
        excess = FillCalculator.round3(net - limit)
        record.add_event(
          :overfill,
          "充装后称重净重#{net}kg, 超过温度修正后最大允许量#{limit}kg(衡器容差#{tolerance_kg}kg), " \
          "超装#{excess}kg; 按TSG 23-2021 8.6.5.1必须及时倒出处置, 否则不允许出站"
        )
      else
        record.status = :ok
        record.add_event(:weight_ok, "充装后复检净重#{net}kg <= 最大允许量#{limit}kg")
      end
    end
  end
end
