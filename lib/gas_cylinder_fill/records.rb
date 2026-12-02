# frozen_string_literal: true

module GasCylinderFill
  class OverfillCorrectionError < Error
  end

  class ReleaseBlockedError < Error
  end

  # 一次充装作业的称重/压力记录与处置轨迹。
  # 状态机:
  #   ok          充装后复检在限内, 待放行
  #   overfilled  称重超装, 必须倒出处置
  #   overpressure 压缩气体20℃换算压力超公称工作压力, 必须泄压处置
  #   corrected   超装/超压处置后复检合格
  #   released    已放行出站
  class FillRecord
    attr_reader :id, :cylinder_code, :medium_key, :limit_kg, :temperature_c, :tare_weight_kg,
                :operator, :created_at, :events
    attr_accessor :status, :gross_weight_kg, :net_kg, :drained_kg,
                  :measured_pressure_mpa, :pressure_at_20c_mpa, :working_pressure_mpa,
                  :released_at

    def initialize(id:, cylinder_code:, medium_key:, limit_kg:, temperature_c:, tare_weight_kg:,
                   operator: nil, created_at: Time.now, status: :weighed)
      @id = id
      @cylinder_code = cylinder_code.to_s
      @medium_key = medium_key.to_sym
      @limit_kg = limit_kg
      @temperature_c = temperature_c.to_f
      @tare_weight_kg = tare_weight_kg
      @operator = operator
      @created_at = created_at
      @status = status.to_sym
      @gross_weight_kg = nil
      @net_kg = nil
      @drained_kg = 0.0
      @measured_pressure_mpa = nil
      @pressure_at_20c_mpa = nil
      @working_pressure_mpa = nil
      @released_at = nil
      @events = []
    end

    def add_event(type, detail)
      @events << { at: Time.now.to_s, type: type.to_s, detail: detail }
    end

    def apply_weight!(gross_weight_kg: nil, net_weight_kg: nil)
      if net_weight_kg
        @net_kg = FillCalculator.round3(net_weight_kg)
        @gross_weight_kg = gross_weight_kg && FillCalculator.round3(gross_weight_kg)
      else
        @gross_weight_kg = FillCalculator.round3(gross_weight_kg)
        tare = tare_weight_kg || 0.0
        @net_kg = FillCalculator.round3(gross_weight_kg - tare)
      end
      @net_kg
    end

    def apply_pressure!(measured_mpa, pressure_20c_mpa, working_pressure_mpa)
      @measured_pressure_mpa = measured_mpa.to_f
      @pressure_at_20c_mpa = pressure_20c_mpa
      @working_pressure_mpa = working_pressure_mpa
    end

    def apply_drain!(drained_kg)
      amount = FillCalculator.round3(drained_kg)
      raise OverfillCorrectionError, "倒出量#{amount}kg不能为负" if amount <= 0
      raise OverfillCorrectionError, "倒出量#{amount}kg超过当前净重#{net_kg}kg" if amount > net_kg + 1e-6
      @drained_kg = FillCalculator.round3(@drained_kg + amount)
      @net_kg = FillCalculator.round3(net_kg - amount)
      amount
    end

    def overfilled?
      status == :overfilled
    end

    def overpressure?
      status == :overpressure
    end

    def releasable?
      %i[ok corrected].include?(status)
    end

    def release!
      raise ReleaseBlockedError, "充装记录#{id}当前状态为#{status}, 超装/超压未按规程处置, 不允许出站" unless releasable?
      @status = :released
      @released_at = Time.now
    end

    def to_h
      {
        id: id, cylinder_code: cylinder_code, medium: medium_key, status: status.to_s,
        operator: operator, created_at: created_at.to_s,
        limit_kg: limit_kg, temperature_c: temperature_c, tare_weight_kg: tare_weight_kg,
        gross_weight_kg: gross_weight_kg, net_kg: net_kg, drained_kg: drained_kg,
        measured_pressure_mpa: measured_pressure_mpa,
        pressure_at_20c_mpa: pressure_at_20c_mpa, working_pressure_mpa: working_pressure_mpa,
        released_at: released_at&.to_s, events: events
      }
    end
  end

  # 站端台账: 置换记录 + 充装记录的内存存储(生产环境应对接气瓶充装信息平台)。
  class Ledger
    def initialize
      @purges = []
      @fills = []
    end

    def add_purge(record)
      @purges << record
      record
    end

    def purge_for?(cylinder_code, medium_key)
      latest_purge_for(cylinder_code, medium_key).is_a?(PurgeRecord)
    end

    def latest_purge_for(cylinder_code, medium_key)
      @purges
        .select { |p| p.cylinder_code == cylinder_code && p.target_medium_key.to_sym == medium_key.to_sym }
        .sort_by(&:performed_at)
        .last
    end

    def purges
      @purges.dup
    end

    def add_fill(record)
      @fills << record
      record
    end

    def fill(id)
      @fills.find { |f| f.id == id } || raise(ArgumentError, "充装记录不存在: #{id}")
    end

    def fills_for(cylinder_code)
      @fills.select { |f| f.cylinder_code == cylinder_code }
    end

    def fills
      @fills.dup
    end
  end
end
