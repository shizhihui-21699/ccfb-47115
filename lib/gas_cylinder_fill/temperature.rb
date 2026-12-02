# frozen_string_literal: true

module GasCylinderFill
  # 环境温度对液化气体最大充装量的修正。
  #
  # 规程给的充装系数(如液化石油气0.42kg/L)是法定硬上限, 按气瓶最高使用温度60℃、
  # 液体密度97%留余隙的口径制定(TSG 23-2021 8.6.5.2)。站控层面再做高温加严:
  # 环境温度高于 TEMP_CORRECTION_START_C(30℃) 后, 按液相热膨胀系数 beta 折减
  # 允许充装质量, 避免热天充得偏满、后续暴晒升压满液。
  # 折减因子 k(T) = 1 / (1 + beta * (T - T_start)), 单调下降且物理量纲正确。
  module TemperatureCorrection
    module_function

    def factor(temp_c, beta: Regulation::LPG_LIQUID_EXPANSION_BETA,
               start_c: Regulation::TEMP_CORRECTION_START_C)
      t = temp_c.to_f
      return 1.0 if t <= start_c
      1.0 / (1.0 + beta.to_f * (t - start_c))
    end

    # 液体密度随温度近似线性膨胀: rho(T) = rho(20) / (1 + beta*(T-20))
    def density_at(density_20c, temp_c, beta)
      return nil if density_20c.nil? || beta.nil?
      density_20c.to_f / (1.0 + beta.to_f * (temp_c.to_f - Regulation::REFERENCE_TEMP_C))
    end

    # 生成一张修正对照表(便于界面/报告展示)
    def table(temps = [20, 25, 30, 35, 40, 45, 50, 55, 60], beta: Regulation::LPG_LIQUID_EXPANSION_BETA)
      temps.map { |t| { temperature_c: t, factor: factor(t, beta: beta).round(5) } }
    end
  end
end
