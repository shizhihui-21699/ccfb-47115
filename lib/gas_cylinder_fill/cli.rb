# frozen_string_literal: true

require "json"

module GasCylinderFill
  # 命令行入口:
  #   ruby bin/fill_station demo                 跑端到端规则演示(内置断言)
  #   ruby bin/fill_station serve [--port 9292] [--data data/station_seed.json]
  #   ruby bin/fill_station check [--file req.json]   读取JSON请求做一次检查(缺省读stdin)
  #   ruby bin/fill_station media                 输出介质规程目录JSON
  class Cli
    def self.start(argv, out: $stdout, err: $stderr)
      new(out: out, err: err).run(argv)
    end

    def initialize(out:, err:)
      @out = out
      @err = err
    end

    def run(argv)
      args = argv.dup
      command = args.shift || "demo"
      case command
      when "demo"
        ok = Demo.run(out: @out)
        ok ? 0 : 1
      when "serve"
        run_serve(args)
      when "check"
        run_check(args)
      when "media"
        run_media
      when "-h", "--help", "help"
        usage
        0
      else
        @err.puts "未知子命令: #{command}"
        usage(@err)
        2
      end
    rescue GasCylinderFill::Error => e
      @err.puts "错误: #{e.message}"
      1
    rescue StandardError => e
      @err.puts "运行异常: #{e.class}: #{e.message}"
      @err.puts(e.backtrace.first(8).join("\n")) if ENV["DEBUG"]
      1
    end

    private

    def run_serve(args)
      options = parse_options(args, port: 9292, host: "127.0.0.1", data: nil)
      station =
        if options[:data]
          station, = CylinderRepository.load_json(options[:data])
          station
        else
          Seed.build_station
        end
      server = ApiServer.new(station: station, port: options[:port].to_i, host: options[:host])
      @out.puts "充装前检查HTTP服务已启动: http://#{options[:host]}:#{server.port}"
      @out.puts "接口: GET /api/media, GET /api/cylinders, POST /api/inspections, " \
                "POST /api/purges, POST /api/fills, POST /api/fills/:id/drain, POST /api/fills/:id/release"
      @out.flush
      begin
        server.start
      rescue Interrupt
        server.shutdown
      end
      0
    end

    def run_check(args)
      options = parse_options(args, file: nil, data: nil)
      raw =
        if options[:file]
          File.read(options[:file], encoding: "utf-8")
        else
          $stdin.read
        end
      payload = JSON.parse(raw)
      station = options[:data] ? CylinderRepository.load_json(options[:data]).first : Seed.build_station
      service = FillingService.new(station: station)
      request = build_request(payload)
      report = service.pre_fill_check(request)
      @out.puts TextReport.render_inspection(report)
      @out.puts JSON.pretty_generate(report.to_h) if payload["json"] || payload[:json]
      case report.decision
      when :allow then 0
      when :needs_purge then 3
      else 1
      end
    end

    def run_media
      @out.puts JSON.pretty_generate(MediaCatalog.default.all.map(&:to_h))
      0
    end

    def build_request(payload)
      sym = payload.each_with_object({}) { |(k, v), h| h[k.to_sym] = v }
      FillRequest.new(
        cylinder_code: sym[:cylinder_code] || sym["cylinder_code"],
        medium_key: sym[:medium_key] || sym["medium_key"],
        ambient_temp_c: sym[:ambient_temp_c] || sym["ambient_temp_c"] || 20.0,
        connector_id: sym[:connector_id] || sym["connector_id"],
        operator: sym[:operator],
        valve_assembly_ok: sym.fetch(:valve_assembly_ok, sym.fetch("valve_assembly_ok", true)),
        appearance_ok: sym.fetch(:appearance_ok, sym.fetch("appearance_ok", true)),
        residual_pressure_mpa: sym[:residual_pressure_mpa] || sym["residual_pressure_mpa"],
        grease_free: sym.fetch(:grease_free, sym.fetch("grease_free", true)),
        damage_reported: sym[:damage_reported] || sym["damage_reported"] || false
      )
    end

    def parse_options(args, defaults)
      opts = defaults.dup
      i = 0
      while i < args.length
        arg = args[i]
        if arg.start_with?("--")
          key = arg[2..].to_sym
          if opts.key?(key)
            value = args[i + 1]
            opts[key] = value
            i += 2
          else
            raise ArgumentError, "未知选项: #{arg}"
          end
        else
          i += 1
        end
      end
      opts
    end

    def usage(stream = @out)
      stream.puts <<~HELP
        用法: ruby bin/fill_station <命令> [选项]
          demo                      跑全部规则场景的端到端演示(内置断言)
          serve [--port 9292] [--host 127.0.0.1] [--data 台账.json]
                                    启动 JSON HTTP 检查服务
          check [--file 请求.json]  执行一次充装前检查(JSON请求, 缺省读标准输入)
          media                     输出介质/周期/系数/接口规程目录
          help                      显示本帮助
      HELP
    end
  end
end
