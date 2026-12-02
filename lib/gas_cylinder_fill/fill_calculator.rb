# frozen_string_literal: true

module GasCylinderFill
  # 一次充装量计算的完整依据, 便于审计和界面展示。
  class FillLimit
    attr_reader :medium_key, :medium_name, :volume_l, :temperature_c,
                :coefficient_kg_per_l, :cap_by_coefficient_kg,
                :density_at_max_temp_kg_per_l, :coefficient_by_density_kg_per_l,
                :cap_by_density_kg, :legal_cap_kg, :temperature_factor,
                :corrected_limit_kg, :temperature_applied

    def initialize(attrs)
      attrs.each { |k, v| instance_variable_set(:"@#{k}", v) }
    end

    def to_h
      {
        medium: medium_key, medium_name: medium_name, volume_l: volume_l,
        ambient_temperature_c: temperature_c,
        regulation_coefficient_kg_per_l: coefficient_kg_per_l,
        cap_by_coefficient_kg: cap_by_coefficient_kg,
        density_at_max_use_temp_kg_per_l: density_at_max_temp_kg_per_l,
        coefficient_by_97pct_density_kg_per_l: coefficient_by_density_kg_per_l,
        cap_by_density_rule_kg: cap_by_density_kg,
        legal_cap_kg: legal_cap_kg,
        temperature_factor: temperature_factor,
        temperature_correction_applied: temperature_applied,
        corrected_max_fill_kg: corrected_limit_kg
      }
    end
  end

  # 充装量计算:
  # 液化气体(含液化石油气):
  #   规程系数法  m1 = V * F(附件B, LPG=0.42)
  #   密度校核法  F' = 0.97 * rho(60℃) (8.6.5.2-1), m2 = V * F'
  #   法定上限    m_cap = min(m1, m2)   (规程要求两者都不大于)
  #   高温修正    m_max = m_cap * k(T_amb)
  # 压缩气体(氧/氢/氮等): 不按质量系数, 按20℃换算压力不超过公称工作压力(8.6.4-1)。
  module FillCalculator
    module_function

    def round3(value)
      (value.to_f * 1000).round / 1000.0
    end

    def liquefied(cylinder, medium, ambient_temp_c)
      volume = cylinder.volume_l
      temp = ambient_temp_c.to_f
      coefficient = medium.filling_coefficient

      cap_by_coefficient = coefficient ? round3(volume * coefficient) : nil

      rho_max = TemperatureCorrection.density_at(
        medium.density_20c_kg_per_l, Regulation::MAX_USE_TEMP_C, medium.expansion_beta
      )
      coefficient_by_density = rho_max ? (Regulation::DENSITY_HEADROOM_RATIO * rho_max).round(4) : nil
      cap_by_density = coefficient_by_density ? round3(volume * coefficient_by_density) : nil

      candidates = [cap_by_coefficient, cap_by_density].compact
      legal_cap = round3(candidates.min)

      if medium.temperature_correction_applicable?
        factor = TemperatureCorrection.factor(temp, beta: medium.expansion_beta)
        applied = temp > Regulation::TEMP_CORRECTION_START_C
      else
        factor = 1.0
        applied = false
      end
      corrected = round3(legal_cap * factor)

      FillLimit.new(
        medium_key: medium.key, medium_name: medium.name, volume_l: volume, temperature_c: temp,
        coefficient_kg_per_l: coefficient,
        cap_by_coefficient_kg: cap_by_coefficient,
        density_at_max_temp_kg_per_l: rho_max&.round(4),
        coefficient_by_density_kg_per_l: coefficient_by_density,
        cap_by_density_kg: cap_by_density,
        legal_cap_kg: legal_cap,
        temperature_factor: factor.round(5),
        corrected_limit_kg: corrected,
        temperature_applied: applied
      )
    end

    # 压缩气体充装压力温度换算(定容、理想气体, 用绝对压力):
    # P20(表压) = (P_T(表压) + Patm) * 293.15 / (T + 273.15) - Patm
    def pressure_at_reference_temperature(pressure_gauge_mpa, temperature_c, reference_c: Regulation::REFERENCE_TEMP_C)
      p_abs = pressure_gauge_mpa.to_f + Regulation::ATM_PRESSURE_MPA
      p_ref_abs = p_abs * (reference_c + 273.15) / (temperature_c.to_f + 273.15)
      (p_ref_abs - Regulation::ATM_PRESSURE_MPA).round(4)
    end
  end
end
