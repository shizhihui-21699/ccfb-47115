# frozen_string_literal: true

require "json"

module GasCylinderFill
  # 气瓶台账(钢印编号 -> Cylinder)。生产环境可替换为数据库/追溯平台适配器,
  # 服务层只依赖 find/all 两个方法。
  class CylinderRepository
    def initialize(cylinders = [])
      @by_code = {}
      cylinders.each { |c| add(c) }
    end

    def add(cylinder)
      if @by_code.key?(cylinder.stamped_code)
        raise ArgumentError, "钢印编号重复: #{cylinder.stamped_code}"
      end
      @by_code[cylinder.stamped_code] = cylinder
    end

    def find(code)
      @by_code.fetch(code.to_s) do
        raise UnknownCylinderError, "台账中查无此钢瓶编号: #{code}"
      end
    end

    def all
      @by_code.values
    end

    def codes
      @by_code.keys
    end

    def size
      @by_code.size
    end

    # 从 data/station_seed.json 一类的台账文件加载。
    # JSON 里日期用 "YYYY-MM-DD" 字符串, Cylinder 构造时会解析。
    # 兼容 to_h 导出的短键名(registered_medium/valve_interface/...)。
    CYLINDER_JSON_KEY_ALIASES = {
      "registered_medium" => "registered_medium_key",
      "valve_interface" => "valve_interface_key",
      "last_fill_medium" => "last_fill_medium_key",
      "current_medium" => "current_medium_key"
    }.freeze

    CYLINDER_JSON_ALLOWED_KEYS = %w[
      stamped_code category registered_medium_key manufactured_date manufactured_year
      last_inspection_date volume_l tare_weight_kg working_pressure_mpa valve_interface_key
      last_fill_medium_key current_medium_key safety_assessment_extension_years
      assessment_date first_fill_after_inspection color_mark_ok owner remark
    ].freeze

    def self.load_json(path)
      data = JSON.parse(File.read(path, encoding: "utf-8"))
      cylinders = (data["cylinders"] || []).map do |h|
        attrs = {}
        h.each do |k, v|
          key = CYLINDER_JSON_KEY_ALIASES[k] || k
          next unless CYLINDER_JSON_ALLOWED_KEYS.include?(key)
          attrs[key.to_sym] = v
        end
        Cylinder.new(**attrs)
      end
      connectors = (data["connectors"] || []).map do |h|
        Connector.new(id: h["id"], interface_key: (h["profile"] || h["interface_key"]).to_sym, name: h["name"])
      end
      station = Station.new(
        repository: new(cylinders),
        connectors: connectors,
        name: data.dig("station", "name") || "充装站"
      )
      [station, data]
    rescue Errno::ENOENT
      raise ArgumentError, "台账文件不存在: #{path}"
    end
  end

  # 一个充装站的运行时聚合: 气瓶台账 + 充装接头库 + 业务台账(置换/充装记录)。
  class Station
    attr_reader :name, :repository, :connectors, :ledger, :config

    def initialize(repository: CylinderRepository.new, connectors: [], ledger: Ledger.new,
                   name: "示范充装站", config: {})
      @name = name
      @repository = repository
      @connectors = connectors.dup
      @connector_by_id = @connectors.each_with_object({}) { |c, h| h[c.id] = c }
      @ledger = ledger
      @config = config
    end

    def connector(id)
      @connector_by_id.fetch(id.to_s) do
        raise UnknownConnectorError, "站端没有编号为#{id}的充装接头"
      end
    end

    def connector?(id)
      @connector_by_id.key?(id.to_s)
    end

    def connector_profiles
      @connectors.map(&:to_h)
    end
  end
end
