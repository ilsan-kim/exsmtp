defmodule Smtpserver.Application do
  @moduledoc """
  1. `tcp_server_options/1` – 런타임 설정(`config/*.exs`, 환경 변수)을 읽어
     `Smtpserver.TcpServer`에 전달할 옵션을 빌드한다.
  2. `tcp_server_child_spec/1` – 위 옵션으로 child spec을 생성한다.
  3. `start/2` – 해당 child spec을 supervision tree에 추가한다.
  """

  use Application

  @impl true
  def start(_type, _args) do
    tcp_server = tcp_server_child_spec()

    children = [
      tcp_server
    ]

    opts = [strategy: :one_for_one, name: Smtpserver.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @doc """
  `Smtpserver.TcpServer`에 전달할 최종 옵션을 구성한다.
  """
  @spec tcp_server_options(keyword()) :: keyword()
  def tcp_server_options(overrides \\ []) do
    default_options = [
      port: 25,
      handler: Smtpserver.ConnectionHandler,
      transport: :gen_tcp
    ]

    config = Application.get_env(:smtpserver, :tcp_server, [])

    default_options
    |> Keyword.merge(config)
    |> Keyword.merge(overrides)
  end

  @doc """
  `Smtpserver.TcpServer` child spec을 생성한다.
  """
  @spec tcp_server_child_spec(keyword()) :: Supervisor.child_spec()
  def tcp_server_child_spec(overrides \\ []) do
    options = tcp_server_options(overrides)
    Supervisor.child_spec({Smtpserver.TcpServer, options}, id: Smtpserver.TcpServer)
  end
end
