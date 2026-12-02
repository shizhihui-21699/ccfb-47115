# frozen_string_literal: true

module GasCylinderFill
  # 充装接头(站侧充装枪/软管接头)。接口规格用 Regulation::VALVE_INTERFACES 的键表示。
  class Connector
    attr_reader :id, :name, :interface_key

    def initialize(id:, interface_key:, name: nil)
      unless Regulation::VALVE_INTERFACES.key?(interface_key.to_sym)
        raise ArgumentError, "未知瓶阀接口规格: #{interface_key}"
      end
      @id = id.to_s
      @interface_key = interface_key.to_sym
      @name = name || Regulation::VALVE_INTERFACES[@interface_key][:label]
    end

    def interface_code
      Regulation::VALVE_INTERFACES[@interface_key][:code]
    end

    def interface_info
      Regulation::VALVE_INTERFACES[@interface_key]
    end

    def to_h
      { id: id, name: name, profile: interface_key, interface_code: interface_code }
    end
  end

  class UnknownConnectorError < Error
  end

  # 接口防错装校验。两层:
  # 1) 气瓶阀出口型式必须是该介质在 GB 15383 中允许的连接型式;
  # 2) 实际使用的充装接头必须与气瓶阀出口完全一致(螺纹规格+旋向/夹箍型式)。
  # 另外按气体燃烧族做硬隔离: 氧气等强助燃/氧化剂只能用右旋(正牙)接口,
  # 可燃气体只能用左旋(反牙)螺纹或乙炔专用夹箍, 物理上无法互换。
  module InterfaceGuard
    module_function

    def check(medium, cylinder_interface_key, connector = nil)
      findings = []
      cyl_info = Regulation::VALVE_INTERFACES[cylinder_interface_key.to_sym]
      if cyl_info.nil?
        findings << Finding.new(
          code: "VALVE_INTERFACE_UNKNOWN", severity: :reject,
          message: "钢瓶瓶阀接口规格#{cylinder_interface_key}不在标准目录内, 无法确认防错装型式",
          details: { cylinder_interface: cylinder_interface_key.to_s }
        )
        return findings
      end

      unless medium.interface_keys.include?(cylinder_interface_key.to_sym)
        findings << Finding.new(
          code: "VALVE_INTERFACE_NOT_ALLOWED", severity: :reject,
          message: "#{medium.name}气瓶应采用#{medium.allowed_interface_codes.join("、")}接口" \
                   "(#{medium.basis}); 该钢瓶实际为#{cyl_info[:code]}(#{cyl_info[:label]}), 接口不符严禁充装",
          details: {
            medium: medium.key, requested_interface: cyl_info[:code],
            allowed_interfaces: medium.allowed_interface_codes
          }
        )
      end

      if connector
        conn_info = connector.interface_info
        if connector.interface_code != cyl_info[:code]
          findings << Finding.new(
            code: "CONNECTOR_INTERFACE_MISMATCH", severity: :reject,
            message: "充装接头#{connector.id}为#{conn_info[:code]}(#{conn_info[:label]}), " \
                     "与钢瓶阀出口#{cyl_info[:code]}(#{cyl_info[:label]})不一致, 接头不能可靠连接, 属混充错装风险",
            details: {
              connector_id: connector.id, connector_interface: connector.interface_code,
              cylinder_interface: cyl_info[:code]
            }
          )
        end

        family_conflict = family_conflict?(medium, conn_info)
        if family_conflict
          findings << Finding.new(
            code: "GAS_FAMILY_INTERFACE_CONFLICT", severity: :reject,
            message: family_conflict,
            details: { medium_family: medium.family, connector_interface: connector.interface_code }
          )
        end
      end

      findings
    end

    # 族级隔离规则, 返回冲突说明字符串; 无冲突返回 nil。
    def family_conflict?(medium, interface_info)
      direction = interface_info[:direction]
      kind = interface_info[:kind]
      case medium.family
      when :oxidizer
        if direction == :left
          "氧气等强氧化性气体严禁使用左旋(反牙)可燃气体接口#{interface_info[:code]}; " \
            "氧气瓶阀为右旋G5/8或W21.8-14(GB 15383表6/表7), 左旋接头物理上不得连接"
        elsif kind == :clamp
          "氧气严禁使用乙炔类夹箍连接#{interface_info[:code]}"
        end
      when :combustible
        if direction == :right && kind == :thread
          "可燃气体严禁使用右旋(正牙)助燃/不燃气体接口#{interface_info[:code]}; " \
            "可燃气体应使用左旋螺纹(G5/8-LH、W21.8-14-LH、M22×1.5-LH)或乙炔专用夹箍"
        end
      end
    end
  end
end
