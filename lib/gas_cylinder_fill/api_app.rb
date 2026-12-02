# frozen_string_literal: true

require "json"

module GasCylinderFill
  # 与传输层无关的 JSON API 应用: 输入(HTTP方法, 路径, 请求体字符串),
  # 输出 [HTTP状态码, JSON响应体]。WEBrick 适配层(ApiServer)和进程内测试都走这里,
  # 路由逻辑只有一份。
  class ApiApp
    def initialize(station:)
      @station = station
      @service = FillingService.new(station: station)
    end

    attr_reader :station, :service

    def handle(method, path, raw_body = "")
      route(method.to_s.upcase, path.to_s, raw_body.to_s)
    rescue FillBlockedError => e
      [422, JSON.generate(error: e.message, report: e.report.to_h)]
    rescue GasCylinderFill::Error => e
      [error_status(e), JSON.generate(error: e.message, error_class: e.class.name)]
    rescue ArgumentError => e
      [400, JSON.generate(error: e.message, error_class: e.class.name)]
    rescue StandardError => e
      [500, JSON.generate(error: "服务内部错误: #{e.message}", error_class: e.class.name)]
    end

    private

    def route(method, path, raw_body)
      case
      when path == "/" || path == "/health"
        respond(200, service_info)
      when path == "/api/media"
        respond(200, media: MediaCatalog.default.all.map(&:to_h))
      when path == "/api/cylinders"
        respond(200, cylinders: station.repository.all.map(&:to_h))
      when (m = path.match(%r{\A/api/cylinders/([^/]+)\z}))
        cylinder = station.repository.find(URI.decode_www_form_component(m[1]))
        respond(200, cylinder: cylinder.to_h)
      when path == "/api/inspections" && method == "POST"
        inspection(raw_body)
      when path == "/api/purges" && method == "POST"
        purge(raw_body)
      when path == "/api/fills" && method == "POST"
        fill(raw_body)
      when (m = path.match(%r{\A/api/fills/([^/]+)/weigh\z})) && method == "POST"
        weigh(m[1], raw_body)
      when (m = path.match(%r{\A/api/fills/([^/]+)/drain\z})) && method == "POST"
        drain(m[1], raw_body)
      when (m = path.match(%r{\A/api/fills/([^/]+)/release\z})) && method == "POST"
        release(m[1])
      when (m = path.match(%r{\A/api/fills/([^/]+)\z}))
        record = station.ledger.fill(m[1])
        respond(200, fill: record.to_h)
      else
        respond(404, error: "未找到接口: #{method} #{path}")
      end
    end

    def inspection(raw_body)
      request = build_request(parse_body(raw_body))
      report = service.pre_fill_check(request)
      status = report.allowed? ? 200 : 422
      respond(status, report: report.to_h)
    end

    def purge(raw_body)
      p = parse_body(raw_body)
      record = service.record_purge!(
        cylinder_code: p["cylinder_code"], target_medium_key: p["target_medium"] || p["medium_key"],
        method: p["method"], operator: p["operator"],
        residual_metric: p["residual_metric"], residual_value: p["residual_value"],
        residual_limit: p["residual_limit"], passed: p["passed"], note: p["note"]
      )
      respond(201, purge: record.to_h)
    end

    def fill(raw_body)
      p = parse_body(raw_body)
      request = build_request(p)
      weighing = {}
      weighing[:gross_weight_kg] = p["gross_weight_kg"] if p.key?("gross_weight_kg")
      weighing[:net_weight_kg] = p["net_weight_kg"] if p.key?("net_weight_kg")
      weighing[:fill_pressure_mpa] = p["fill_pressure_mpa"] if p.key?("fill_pressure_mpa")
      record = service.fill!(request, weighing, id: p["id"], operator: p["operator"])
      status = record.overfilled? || record.overpressure? ? 422 : 201
      respond(status, fill: record.to_h,
              message: record.overfilled? ? "充装后复检超装, 已记录, 请调用 /drain 倒出" : nil)
    end

    def weigh(fill_id, raw_body)
      p = parse_body(raw_body)
      record = service.weigh_fill!(fill_id, p["gross_weight_kg"].to_f)
      respond(record.overfilled? ? 422 : 200, fill: record.to_h)
    end

    def drain(fill_id, raw_body)
      p = parse_body(raw_body)
      record = service.drain_excess!(fill_id, p["drained_kg"], operator: p["operator"])
      respond(record.status == :corrected ? 200 : 422, fill: record.to_h)
    end

    def release(fill_id)
      record = service.release_fill!(fill_id)
      respond(200, fill: record.to_h)
    end

    def service_info
      {
        service: "gas-cylinder-pre-fill-inspection",
        version: VERSION,
        rules: Regulation::RULES_SOURCE,
        station: station.name,
        endpoints: [
          "GET  /health", "GET  /api/media", "GET  /api/cylinders",
          "GET  /api/cylinders/:code", "POST /api/inspections", "POST /api/purges",
          "POST /api/fills", "POST /api/fills/:id/weigh",
          "POST /api/fills/:id/drain", "POST /api/fills/:id/release", "GET  /api/fills/:id"
        ]
      }
    end

    def build_request(p)
      FillRequest.new(
        cylinder_code: p["cylinder_code"],
        medium_key: p["medium_key"] || p["medium"],
        ambient_temp_c: p["ambient_temp_c"] || 20.0,
        connector_id: p["connector_id"],
        operator: p["operator"],
        valve_assembly_ok: p.fetch("valve_assembly_ok", true),
        appearance_ok: p.fetch("appearance_ok", true),
        residual_pressure_mpa: p["residual_pressure_mpa"],
        grease_free: p.fetch("grease_free", true),
        damage_reported: p.fetch("damage_reported", false)
      )
    end

    def parse_body(raw)
      return {} if raw.nil? || raw.to_s.empty?
      JSON.parse(raw)
    rescue JSON::ParserError => e
      raise ArgumentError, "请求体不是合法JSON: #{e.message}"
    end

    def error_status(error)
      case error
      when UnknownCylinderError, UnknownMediumError, UnknownConnectorError then 404
      when PurgeVerificationError, ReleaseBlockedError, OverfillCorrectionError then 422
      else 500
      end
    end

    def respond(status, payload)
      [status, JSON.generate(payload)]
    end
  end
end
