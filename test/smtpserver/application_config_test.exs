defmodule Smtpserver.ApplicationConfigTest do
  use ExUnit.Case, async: true

  alias Smtpserver.Application, as: SmtpApp

  setup do
    on_exit(fn ->
      Application.delete_env(:smtpserver, :tcp_server)
    end)
  end

  describe "tcp_server_options/1" do
    test "builds options from application env with overrides" do
      Application.put_env(:smtpserver, :tcp_server, port: 2_600, max_connections: 10)

      opts = SmtpApp.tcp_server_options(handler_opts: [timeout: 5_000])

      assert Keyword.get(opts, :port) == 2_600
      assert Keyword.get(opts, :max_connections) == 10
      assert Keyword.get(opts, :handler) == Smtpserver.ConnectionHandler
      assert Keyword.get(opts, :handler_opts) == [timeout: 5_000]
    end
  end

  describe "tcp_server_child_spec/1" do
    test "wraps options into a child spec for the supervisor tree" do
      Application.put_env(:smtpserver, :tcp_server, port: 2_601)

      child_spec = SmtpApp.tcp_server_child_spec(handler_opts: [collector: self()])

      assert %{start: {Smtpserver.TcpServer, :start_link, [child_opts]}} = child_spec
      assert Keyword.get(child_opts, :port) == 2_601
    end
  end
end
