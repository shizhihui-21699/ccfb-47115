# frozen_string_literal: true

module GasCylinderFill
  # 所有领域错误的基类
  class Error < StandardError; end

  # 钢瓶台账中查无此钢印编号
  class UnknownCylinderError < Error; end

  # 钢瓶建档参数不合法(钢印编号/日期/类别/接口等)
  class InvalidCylinderError < Error; end

  # 充装前检查未放行却尝试充装时抛出, 携带完整检查报告。
  class FillBlockedError < Error
    attr_reader :report

    def initialize(report)
      @report = report
      reasons = report.reject_codes.any? ? report.reject_codes.join(",") : report.action_codes.join(",")
      super("充装被拦截(decision=#{report.decision}): #{reasons}")
    end
  end
end
