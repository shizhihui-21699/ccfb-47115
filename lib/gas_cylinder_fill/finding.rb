# frozen_string_literal: true

module GasCylinderFill
  # 一条检查发现。severity:
  #   :reject 必须拒充(硬性安全/合规红线)
  #   :action 暂不放行, 完成指定处置(如置换)后可重新检查
  #   :info   提示性信息(检验有效期、温度修正量等), 不阻断
  class Finding
    attr_reader :code, :severity, :message, :details

    def initialize(code:, severity:, message:, details: {})
      unless %i[reject action info].include?(severity)
        raise ArgumentError, "未知 finding 级别: #{severity}"
      end
      @code = code.to_s
      @severity = severity
      @message = message
      @details = details
    end

    def reject?
      severity == :reject
    end

    def action?
      severity == :action
    end

    def info?
      severity == :info
    end

    def to_h
      { code: code, severity: severity.to_s, message: message, details: stringify(details) }
    end

    private

    def stringify(hash)
      hash.each_with_object({}) do |(k, v), out|
        out[k.to_s] = case v
                      when Date, Time then v.to_s
                      when Symbol then v.to_s
                      else v
                      end
      end
    end
  end

  # 一次充装前检查请求(站端录入/接口提交的原始参数)。
  class FillRequest
    attr_reader :cylinder_code, :medium_key, :ambient_temp_c, :connector_id, :operator,
                :valve_assembly_ok, :appearance_ok, :residual_pressure_mpa,
                :grease_free, :damage_reported, :note

    def initialize(cylinder_code:, medium_key:, ambient_temp_c: Regulation::REFERENCE_TEMP_C,
                   connector_id: nil, operator: nil, valve_assembly_ok: true, appearance_ok: true,
                   residual_pressure_mpa: nil, grease_free: true, damage_reported: false, note: nil)
      @cylinder_code = cylinder_code.to_s
      @medium_key = medium_key.to_sym
      @ambient_temp_c = ambient_temp_c.to_f
      @connector_id = connector_id.nil? ? nil : connector_id.to_s
      @operator = operator
      @valve_assembly_ok = valve_assembly_ok ? true : false
      @appearance_ok = appearance_ok ? true : false
      @residual_pressure_mpa = residual_pressure_mpa && residual_pressure_mpa.to_f
      @grease_free = grease_free ? true : false
      @damage_reported = damage_reported ? true : false
      @note = note
    end

    def to_h
      {
        cylinder_code: cylinder_code, medium_key: medium_key, ambient_temp_c: ambient_temp_c,
        connector_id: connector_id, operator: operator, valve_assembly_ok: valve_assembly_ok,
        appearance_ok: appearance_ok, residual_pressure_mpa: residual_pressure_mpa,
        grease_free: grease_free, damage_reported: damage_reported, note: note
      }
    end
  end

  # 充装前检查报告(决策 + 全部发现 + 充装量计算结果)。
  class InspectionReport
    DECISIONS = %i[allow needs_purge reject].freeze

    attr_reader :cylinder, :request, :decision, :findings, :fill_limit, :checked_at

    def initialize(cylinder:, request:, decision:, findings:, fill_limit: nil, checked_at: Time.now)
      @cylinder = cylinder
      @request = request
      @decision = decision
      @findings = findings
      @fill_limit = fill_limit
      @checked_at = checked_at
    end

    def allowed?
      decision == :allow
    end

    def needs_purge?
      decision == :needs_purge
    end

    def rejected?
      decision == :reject
    end

    def findings_for(severity)
      findings.select { |f| f.severity == severity }
    end

    def reject_codes
      findings_for(:reject).map(&:code)
    end

    def action_codes
      findings_for(:action).map(&:code)
    end

    def to_h
      {
        decision: decision.to_s,
        cylinder_code: cylinder.stamped_code,
        medium: request.medium_key.to_s,
        ambient_temp_c: request.ambient_temp_c,
        checked_at: checked_at.to_s,
        max_fill_kg: fill_limit && fill_limit.corrected_limit_kg,
        fill_limit: fill_limit && fill_limit.to_h,
        findings: findings.map(&:to_h)
      }
    end
  end
end
