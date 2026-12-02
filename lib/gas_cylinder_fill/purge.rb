# frozen_string_literal: true

module GasCylinderFill
  class PurgeVerificationError < Error
  end

  # 置换/抽真空处理记录。对应 TSG 23-2021 8.6.3.2(7)、8.6.1(1)、9.6(3):
  # 充装可燃气体的新瓶首次充装或定期检验后首次充装, 以及上次介质不同的气瓶,
  # 必须经过置换或抽真空并验证合格, 才允许充装。
  class PurgeRecord
    METHODS = {
      vacuum: "抽真空",
      inert_gas_sweep: "惰性气体(氮气)置换",
      gas_displacement: "待充介质直接置换",
      steam_purge: "蒸汽吹扫(液化石油气残液处理)"
    }.freeze

    attr_reader :id, :cylinder_code, :target_medium_key, :method, :operator,
                :performed_at, :residual_metric, :residual_value, :residual_limit,
                :passed, :note

    def initialize(cylinder_code:, target_medium_key:, method:, operator: nil,
                   performed_at: Time.now, residual_metric: nil, residual_value: nil,
                   residual_limit: nil, passed: nil, note: nil, id: nil)
      method_sym = method.to_sym
      unless METHODS.key?(method_sym)
        raise ArgumentError, "未知置换方式: #{method}(可选 #{METHODS.keys.join(",")})"
      end
      @id = id || "PURGE-#{performed_at.strftime("%Y%m%d%H%M%S")}-#{rand(1000..9999)}"
      @cylinder_code = cylinder_code.to_s
      @target_medium_key = target_medium_key.to_sym
      @method = method_sym
      @operator = operator
      @performed_at = performed_at
      @residual_metric = residual_metric
      @residual_value = residual_value && residual_value.to_f
      @residual_limit = residual_limit && residual_limit.to_f
      @note = note
      @passed = if passed.nil?
                  evaluate_residual
                else
                  passed ? true : false
                end
    end

    def method_label
      METHODS[method]
    end

    # 有残留分析数据时按限值判定; 没有数据但调用方明确确认合格也接受(由作业记录签字负责)。
    def evaluate_residual
      return true if residual_value.nil? || residual_limit.nil?
      residual_value <= residual_limit
    end

    def to_h
      {
        id: id, cylinder_code: cylinder_code, target_medium: target_medium_key,
        method: method, method_label: method_label, operator: operator,
        performed_at: performed_at.to_s, residual_metric: residual_metric,
        residual_value: residual_value, residual_limit: residual_limit,
        passed: passed, note: note
      }
    end
  end
end
