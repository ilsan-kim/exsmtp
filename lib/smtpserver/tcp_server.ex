defmodule Smtpserver.TcpServer do
  @moduledoc """
  TCP 수신 전용 GenServer.

  - 리스너 소켓을 열고 지정된 수만큼 accept 루프를 돌린다.
  - 각 연결은 `Smtpserver.ConnectionHandler` (혹은 옵션으로 주입된 핸들러)에게 위임된다.
  - 동시에 처리 가능한 연결 수(`:max_connections`)를 초과하면 소켓을 닫아 백프레셔를 건다.
  """

  use GenServer
  require Logger

  alias __MODULE__, as: State

  @default_max_connections 100
  @default_listen_opts [:binary, packet: :line, active: false, reuseaddr: true]

  defstruct [
    :port,
    :listen_socket,
    transport: :gen_tcp,
    transport_opts: [],
    listen_opts: @default_listen_opts,
    handler: Smtpserver.ConnectionHandler,
    handler_opts: [],
    max_connections: @default_max_connections,
    active_connections: 0,
    monitors: %{},
    shutting_down?: false
  ]

  @typedoc "Internal immutable state record held by the GenServer."
  @type t :: %State{
          port: :inet.port_number(),
          listen_socket: term() | nil,
          transport: module(),
          transport_opts: keyword(),
          listen_opts: [:gen_tcp.option()],
          handler: module(),
          handler_opts: keyword(),
          max_connections: pos_integer(),
          active_connections: non_neg_integer(),
          monitors: %{reference() => %{pid: pid(), socket: :inet.socket()}},
          shutting_down?: boolean()
        }

  @typedoc "Runtime options accepted by `start_link/1`."
  @type option ::
          {:port, :inet.port_number()}
          | {:transport, module()}
          | {:transport_opts, keyword()}
          | {:listen_opts, [:gen_tcp.option()]}
          | {:handler, module()}
          | {:handler_opts, keyword()}
          | {:max_connections, pos_integer()}
          | {:name, GenServer.name()}

  @doc """
  Supervisor 사용을 위한 spec 정의 -> `Smtpserver.TcpServer`를 트리 안에 넣을 수 있다.
  """
  @spec child_spec([option()]) :: Supervisor.child_spec()
  def child_spec(opts) do
    %{
      id: Keyword.get(opts, :id, __MODULE__),
      start: {__MODULE__, :start_link, [opts]},
      restart: :permanent,
      shutdown: 5_000
    }
  end

  @doc """
  TCP 서버 프로세스를 시작한다.

  필수 옵션:
    * `:port` – 수신할 포트 번호

  선택 옵션:
    * `:transport` – 기본값 `:gen_tcp`
    * `:handler` – 기본값 `Smtpserver.ConnectionHandler`
    * 기타 사항들은 `option()` 타입 참고
  """
  @spec start_link([option()]) :: GenServer.on_start()
  def start_link(opts) do
    name = Keyword.get(opts, :name)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc """
  현재 활성 연결 수를 조회한다.
  """
  @spec active_connection_count(GenServer.server()) :: non_neg_integer()
  def active_connection_count(server) do
    GenServer.call(server, :active_connections)
  end

  @doc """
  기본 TCP listen 옵션을 반환한다.
  """
  @spec default_listen_opts() :: [:gen_tcp.option()]
  def default_listen_opts, do: @default_listen_opts

  @impl true
  def init(opts) do
    state = build_state(opts)

    case open_listener(state) do
      {:ok, state} -> {:ok, state, {:continue, :accept}}
      {:error, reason} -> {:stop, reason, state}
    end
  end

  @impl true
  def handle_continue(:accept, state) do
    case accept_once(state) do
      # accept 성공시 반복 // 현재는 하나의 루프만 도는중...
      {:ok, new_state} ->
        {:noreply, new_state, {:continue, :accept}}

      {:error, :closed} ->
        {:stop, :normal, state}

      {:error, reason} ->
        Logger.warning("accept 실패: #{inspect(reason)}")
        Process.send_after(self(), :retry_accept, 100)
        {:noreply, state}
    end
  end

  @impl true
  def handle_call(:active_connections, _from, state) do
    {:reply, state.active_connections, state}
  end

  @impl true
  def handle_info(:retry_accept, state) do
    {:noreply, state, {:continue, :accept}}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    if Map.has_key?(state.monitors, ref) do
      state =
        state
        |> handle_connection_exit(ref)
        |> update_in([:monitors], &Map.delete(&1, ref))

      {:noreply, state}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  @impl true
  def terminate(_reason, state) do
    close_listener(state)
    :ok
  end

  @doc """
  Listener를 열고 accept 루프를 돌리기 위해 내부 상태를 구성한다.
  """
  @spec build_state([option()]) :: t()
  def build_state(opts) do
    %State{
      port: Keyword.fetch!(opts, :port),
      transport: Keyword.get(opts, :transport, :gen_tcp),
      transport_opts: Keyword.get(opts, :transport_opts, []),
      listen_opts: Keyword.get(opts, :listen_opts, default_listen_opts()),
      handler: Keyword.get(opts, :handler, Smtpserver.ConnectionHandler),
      handler_opts: Keyword.get(opts, :handler_opts, []),
      max_connections: Keyword.get(opts, :max_connections, @default_max_connections)
    }
  end

  @doc """
  transport 모듈을 사용해 리스너 소켓을 닫는다.
  """
  @spec close_listener(t()) :: :ok
  def close_listener(state) do
    if state.listen_socket do
      transport = state.transport
      transport.close(state.listen_socket)
    end

    :ok
  end

  @doc """
  Transport 모듈을 사용해 리스너 소켓을 연다.

  성공 시 `state.listen_socket`을 채운 튜플 `{:ok, state}`를 반환하고,
  실패 시 해당 에러를 그대로 전달한다.
  """
  @spec open_listener(State.t()) :: {:ok, State.t()} | {:error, term()}
  def open_listener(state) do
    transport = state.transport
    port = state.port
    listen_opts = state.listen_opts ++ state.transport_opts

    with {:ok, listen_socket} <- transport.listen(port, listen_opts) do
      {:ok, %{state | listen_socket: listen_socket}}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  단일 accept 시도를 수행한다.

  수락에 성공하면 `dispatch_connection/2`를 호출해 적절히 처리하고,
  실패하면 `{:error, reason}` 튜플을 반환한다.
  """
  @spec accept_once(t()) :: {:ok, t()} | {:error, term()}
  def accept_once(state) do
    transport = state.transport

    with {:ok, socket} <- transport.accept(state.listen_socket) do
      dispatch_connection(state, socket)
    else
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  새로 수락한 소켓을 연결 카운트 한도와 핸들러 설정에 따라 처리한다.

  - 연결 한도를 초과하면 즉시 소켓을 닫는다.
  - 허용 가능한 경우 비동기적으로 핸들러를 실행하고 모니터한다.
  """
  @spec dispatch_connection(State.t(), term()) :: {:ok, t()}
  def dispatch_connection(state, socket) do
    max_connections = state.max_connections
    active_connections = state.active_connections

    dispatch_connection_state(state, socket, max_connections, active_connections)
  end

  defp dispatch_connection_state(state, socket, max_connections, active_connections)
       when max_connections > 0 and active_connections >= max_connections do
    transport = state.transport
    transport.close(socket)
    {:ok, state}
  end

  defp dispatch_connection_state(state, socket, _max_connections, _active_connections) do
    handler = state.handler
    opts = state.handler_opts ++ [transport: state.transport]
    {:ok, pid} = Task.start_link(fn -> handler.serve(socket, opts) end)

    transport = state.transport
    transport.controlling_process(socket, pid)

    monitor_ref = Process.monitor(pid)

    monitor_payload = %{pid: pid, socket: socket}

    state = %{
      state
      | active_connections: state.active_connections + 1,
        monitors: Map.put(state.monitors, monitor_ref, monitor_payload)
    }

    {:ok, state}
  end

  @doc """
  핸들러 프로세스 종료 시점에 호출되어 `active_connections`를 감소시키는 헬퍼.
  """
  @spec handle_connection_exit(State.t(), reference()) :: t()
  def handle_connection_exit(state, ref) do
    case Map.pop(state.monitors, ref) do
      {nil, monitors} ->
        %{state | monitors: monitors}

      {%{socket: socket}, monitors} ->
        transport = state.transport
        transport.shutdown(socket, :read_write)
        transport.close(socket)
        %{state | active_connections: max(state.active_connections - 1, 0), monitors: monitors}
    end
  end
end
