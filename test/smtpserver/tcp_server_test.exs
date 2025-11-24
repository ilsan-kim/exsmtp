defmodule Smtpserver.TcpServerTest do
  use ExUnit.Case, async: true

  alias Smtpserver.TcpServer

  defmodule FakeTransport do
    @moduledoc false

    def start_link(sockets) do
      Agent.start_link(fn ->
        %{sockets: sockets, closed: [], listener_closed: 0, listener_open?: true}
      end)
    end

    def listen(_port, opts) do
      state = Keyword.fetch!(opts, :state)
      {:ok, {:listener, state}}
    end

    def accept(listener = {:listener, state}) do
      case Agent.get_and_update(state, fn
             %{listener_open?: false} = data ->
               {{:closed, nil}, data}

             %{sockets: [socket | rest]} = data ->
               {{:ok, socket}, %{data | sockets: rest}}

             data ->
               {{:empty, nil}, data}
           end) do
        {:ok, socket} ->
          {:ok, {socket, state}}

        {:closed, _} ->
          {:error, :closed}

        {:empty, _} ->
          Process.sleep(10)
          accept(listener)
      end
    end

    def controlling_process(_socket, _pid), do: :ok
    def setopts(_socket, _opts), do: :ok
    def shutdown(_socket, _how), do: :ok

    def close({:listener, state}) do
      Agent.update(state, fn data ->
        data
        |> Map.update!(:listener_closed, &(&1 + 1))
        |> Map.put(:listener_open?, false)
      end)

      :ok
    end

    def close({socket, state}) do
      Agent.update(state, fn data ->
        Map.update!(data, :closed, fn closed -> Enum.uniq([socket | closed]) end)
      end)

      :ok
    end

    def closed?(state, socket) do
      Agent.get(state, fn data -> socket in data.closed end)
    end
  end

  defmodule FakeHandler do
    @moduledoc false

    def serve({socket, _state_ref}, opts) do
      send(Keyword.fetch!(opts, :collector), {:served, socket})
      :ok
    end
  end

  defmodule FakeBlockingHandler do
    @moduledoc false

    def serve({socket, _state_ref}, opts) do
      owner = Keyword.fetch!(opts, :owner)
      send(owner, {:serving, socket, self()})

      receive do
        {:release, ^socket} -> :ok
      after
        5_000 -> :ok
      end
    end
  end

  describe "start_link/1" do
    test "accepts sockets and delegates each connection to the handler" do
      {:ok, transport_state} = FakeTransport.start_link([:sock1, :sock2])

      {:ok, pid} =
        TcpServer.start_link(
          port: 2_525,
          transport: FakeTransport,
          transport_opts: [state: transport_state],
          handler: FakeHandler,
          handler_opts: [collector: self()],
          acceptor_count: 1,
          max_connections: 5
        )

      on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid) end)

      assert_receive {:served, :sock1}, 200
      assert_receive {:served, :sock2}, 200
    end

    test "closes sockets when max_connections is exceeded" do
      {:ok, transport_state} = FakeTransport.start_link([:primary, :overflow])

      {:ok, pid} =
        TcpServer.start_link(
          port: 2_526,
          transport: FakeTransport,
          transport_opts: [state: transport_state],
          handler: FakeBlockingHandler,
          handler_opts: [owner: self()],
          acceptor_count: 1,
          max_connections: 1
        )

      on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid) end)

      assert_receive {:serving, :primary, handler_pid}, 200
      refute_receive {:serving, :overflow, _}, 100

      assert FakeTransport.closed?(transport_state, :overflow),
             "overflow socket should be closed when the server is saturated"

      send(handler_pid, {:release, :primary})
    end
  end
end
