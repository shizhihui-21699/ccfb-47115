# frozen_string_literal: true

module GasCylinderFill
  # 一种充装介质的规程参数目录项。
  class Medium
    attr_reader :key, :name, :formula, :family, :state,
                :cycle_key, :life_key, :interface_keys,
                :working_pressure_mpa, :filling_coefficient,
                :density_20c_kg_per_l, :expansion_beta,
                :grease_free_required, :color, :basis

    def initialize(spec)
      @key = spec[:key]
      @name = spec[:name]
      @formula = spec[:formula]
      @family = spec[:family]          # :oxidizer | :combustible | :inert | :supporter | :toxic_corrosive
      @state = spec[:state]            # :compressed | :liquefied | :liquefied_high_pressure | :dissolved
      @cycle_key = spec[:cycle_key]
      @life_key = spec[:life_key]
      @interface_keys = spec[:interface_keys]
      @working_pressure_mpa = spec[:working_pressure_mpa]
      @filling_coefficient = spec[:filling_coefficient]
      @density_20c_kg_per_l = spec[:density_20c_kg_per_l]
      @expansion_beta = spec[:expansion_beta]
      @grease_free_required = spec[:grease_free_required] || false
      @color = spec[:color]
      @basis = spec[:basis]
    end

    # 该介质对应气瓶的定期检验周期(年), TSG 23-2021 表9-1
    def inspection_cycle_years
      Regulation::INSPECTION_CYCLE_YEARS.fetch(cycle_key)
    end

    # 该介质对应气瓶品种的设计使用年限(年), TSG 23-2021 表3-5
    def design_life_years
      Regulation::DESIGN_LIFE_YEARS.fetch(life_key)
    end

    def allowed_interface_codes
      interface_keys.map { |k| Regulation::VALVE_INTERFACES[k][:code] }
    end

    def allows_interface_key?(interface_key)
      interface_keys.include?(interface_key.to_sym)
    end

    def liquefied?
      state == :liquefied || state == :liquefied_high_pressure
    end

    # 只有低压液化气体(有密度和膨胀系数)才做温度折减; 高压液化气体按规程系数表取。
    def temperature_correction_applicable?
      state == :liquefied && !expansion_beta.nil?
    end

    def to_h
      {
        key: key, name: name, formula: formula, family: family, state: state,
        inspection_cycle_years: inspection_cycle_years, design_life_years: design_life_years,
        allowed_interfaces: allowed_interface_codes,
        filling_coefficient_kg_per_l: filling_coefficient,
        density_20c_kg_per_l: density_20c_kg_per_l,
        working_pressure_mpa: working_pressure_mpa,
        grease_free_required: grease_free_required, color: color, basis: basis
      }
    end
  end

  class UnknownMediumError < Error
  end

  # 介质目录, 默认从 Regulation::MEDIA_SPECS 构建。
  class MediaCatalog
    def initialize(specs = Regulation::MEDIA_SPECS)
      @media = specs.map { |spec| Medium.new(spec) }
      @by_key = @media.each_with_object({}) { |m, h| h[m.key] = m }
    end

    def get(key)
      k = key.to_sym
      @by_key[k] || raise(UnknownMediumError, "未收录的充装介质: #{key}(目录: #{keys.join(",")})")
    end

    def find_by_name(name)
      @media.find { |m| m.name == name.to_s } || raise(UnknownMediumError, "未收录的充装介质名称: #{name}")
    end

    def all
      @media
    end

    def keys
      @by_key.keys
    end

    def self.default
      @default ||= new
    end
  end
end
