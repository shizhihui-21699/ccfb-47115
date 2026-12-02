# frozen_string_literal: true

require "date"

module GasCylinderFill
  # 钢瓶台账中的一只气瓶。钢印编号 stamped_code 是唯一身份,
  # 制造年份/制造日期、上次检验日期、容积、皮重、瓶阀接口、上次充装介质都来自制造钢印、
  # 检验标志和充装追溯记录。
  class Cylinder
    CODE_PATTERN = /\A[A-Za-z0-9][A-Za-z0-9._\-]{3,31}\z/

    attr_reader :stamped_code, :category, :registered_medium_key,
                :manufactured_date, :manufactured_year,
                :last_inspection_date, :volume_l, :tare_weight_kg,
                :working_pressure_mpa, :valve_interface_key,
                :last_fill_medium_key, :current_medium_key,
                :safety_assessment_extension_years, :assessment_date,
                :first_fill_after_inspection, :color_mark_ok, :owner, :remark

    def initialize(stamped_code:, category: :steel_seamless, registered_medium_key:,
                   manufactured_date: nil, manufactured_year: nil,
                   last_inspection_date: nil, volume_l: nil, tare_weight_kg: nil,
                   working_pressure_mpa: nil, valve_interface_key:,
                   last_fill_medium_key: nil, current_medium_key: nil,
                   safety_assessment_extension_years: 0, assessment_date: nil,
                   first_fill_after_inspection: false, color_mark_ok: true,
                   owner: nil, remark: nil)
      code = stamped_code.to_s.strip
      unless CODE_PATTERN.match?(code)
        raise InvalidCylinderError, "钢印编号不合规(需4-32位字母数字/.-且以字母数字开头): #{stamped_code.inspect}"
      end
      unless Regulation::DESIGN_LIFE_YEARS.key?(category.to_sym)
        raise InvalidCylinderError, "未知气瓶品种类别: #{category}"
      end
      unless Regulation::VALVE_INTERFACES.key?(valve_interface_key.to_sym)
        raise InvalidCylinderError, "未知瓶阀接口: #{valve_interface_key}"
      end

      @stamped_code = code
      @category = category.to_sym
      @registered_medium_key = registered_medium_key.to_sym
      @manufactured_date = coerce_date(manufactured_date) || date_from_year(manufactured_year)
      @manufactured_year = manufactured_year || (@manufactured_date && @manufactured_date.year)
      @last_inspection_date = coerce_date(last_inspection_date)
      @volume_l = volume_l && volume_l.to_f
      @tare_weight_kg = tare_weight_kg && tare_weight_kg.to_f
      @working_pressure_mpa = working_pressure_mpa && working_pressure_mpa.to_f
      @valve_interface_key = valve_interface_key.to_sym
      @last_fill_medium_key = last_fill_medium_key && last_fill_medium_key.to_sym
      @current_medium_key = current_medium_key && current_medium_key.to_sym
      @safety_assessment_extension_years = safety_assessment_extension_years.to_i
      @assessment_date = coerce_date(assessment_date)
      @first_fill_after_inspection = first_fill_after_inspection ? true : false
      @color_mark_ok = color_mark_ok ? true : false
      @owner = owner
      @remark = remark

      unless @manufactured_date
        raise InvalidCylinderError, "钢瓶#{code}缺少制造年份/制造日期"
      end
      if @manufactured_date > Date.today + 1
        raise InvalidCylinderError, "钢瓶#{code}制造日期晚于今天: #{@manufactured_date}"
      end
    end

    def valve_interface_code
      Regulation::VALVE_INTERFACES[@valve_interface_key][:code]
    end

    # 表3-5 基准设计使用年限
    def base_design_life_years
      Regulation::DESIGN_LIFE_YEARS.fetch(category)
    end

    # 考虑安全评估延长(并受3.7/9.3上限约束)后的实际使用年限
    def effective_design_life_years
      base = base_design_life_years
      cap = Regulation::LIFE_EXTENSION_CAP_YEARS[category]
      extended = base + safety_assessment_extension_years
      cap ? [extended, cap].min : extended
    end

    # 达到报废年限的日期(制造日期 + 实际使用年限)
    def retirement_date
      add_years(manufactured_date, effective_design_life_years)
    end

    def assessed_extension?
      safety_assessment_extension_years > 0
    end

    # 下次检验日期: 有上次检验日期从该日起算, 否则首次检验从制造日期起算(9.3)
    def inspection_due_date(cycle_years)
      base = last_inspection_date || manufactured_date
      add_years(base, cycle_years)
    end

    # Date#>> 的参数是月, 这里按年加(保留日, 2月29日由Date自动落到2月末)
    def add_years(date, years)
      date >> (years.to_i * 12)
    end

    def overdue_for_cycle?(cycle_years, on)
      on > inspection_due_date(cycle_years)
    end

    def age_years(on)
      ((on - manufactured_date) / 365.25).round(1)
    end

    # 充装完成后更新瓶内介质追溯状态
    def mark_filled!(medium_key)
      @last_fill_medium_key = medium_key.to_sym
      @current_medium_key = medium_key.to_sym
      @first_fill_after_inspection = false
    end

    def to_h
      {
        stamped_code: stamped_code, category: category, registered_medium: registered_medium_key,
        manufactured_date: manufactured_date.to_s, manufactured_year: manufactured_year,
        last_inspection_date: last_inspection_date&.to_s, volume_l: volume_l,
        tare_weight_kg: tare_weight_kg, working_pressure_mpa: working_pressure_mpa,
        valve_interface: valve_interface_key, valve_interface_code: valve_interface_code,
        last_fill_medium: last_fill_medium_key, current_medium: current_medium_key,
        effective_design_life_years: effective_design_life_years,
        retirement_date: retirement_date.to_s,
        safety_assessment_extension_years: safety_assessment_extension_years,
        first_fill_after_inspection: first_fill_after_inspection
      }
    end

    def self.coerce_date(value)
      return nil if value.nil? || value.to_s.empty?
      return value if value.is_a?(Date)
      Date.parse(value.to_s)
    rescue ArgumentError
      raise InvalidCylinderError, "无法解析日期: #{value.inspect}"
    end

    private

    def coerce_date(value)
      self.class.coerce_date(value)
    end

    def date_from_year(year)
      return nil if year.nil?
      y = year.to_i
      raise InvalidCylinderError, "制造年份不合理: #{year}" if y < 1900 || y > Date.today.year + 1
      Date.new(y, 1, 1)
    end
  end
end
