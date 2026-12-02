# frozen_string_literal: true

require "webrick"
require "json"

module GasCylinderFill
  # WEBrick 传输适配层: 把 HTTP 请求转给与传输无关的 ApiApp 处理。
  # 业务路由/校验/状态码全部在 ApiApp, 进程内测试直接调用 ApiApp, 不走 socket。
  class ApiServer
    def initialize(station:, port: 9292, host: "127.0.0.1", logger: nil)
      @app = ApiApp.new(station: station)
      @server = WEBrick::HTTPServer.new(
        Port: port, Host: host,
        Logger: logger || WEBrick::Log.new($stderr, WEBrick::Log::WARN),
        AccessLog: []
      )
      @server.mount_proc "/" do |req, res|
        status, body = @app.handle(req.request_method, req.path, req.body.to_s)
        res.status = status
        res["Content-Type"] = "application/json; charset=utf-8"
        res.body = body
      end
    end

    def port
      @server.listeners.first.addr[1]
    end

    def start
      @server.start
    end

    def shutdown
      @server.shutdown
    end

    attr_reader :server, :app
  end
end
