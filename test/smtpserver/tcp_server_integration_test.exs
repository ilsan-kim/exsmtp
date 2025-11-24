defmodule Smtpserver.TcpServerIntegrationTest do
  use ExUnit.Case, async: true

  alias Smtpserver.TcpServer

  defmodule Transport do
    @moduledoc false
    import Kernel, except: [send: 2]

    def start_link(script \\ []) do
      Agent.start_link(fn ->
        %{
          script: script,
          sent: [],
          listener_open?: true,
          controlling_process: nil,
          owner: nil,
          socket_closed?: false
        }
      end)
    end

    def listen(_port, opts) do
      state = Keyword.fetch!(opts, :state)
      owner = Keyword.get(opts, :owner)

      Agent.update(state, &Map.put(&1, :owner, owner))

      {:ok, {:listener, state}}
    end

    def accept({:listener, state}) do
      Agent.get_and_update(state, fn
        %{listener_open?: false} = data ->
          {{:error, :closed}, data}

        %{listener_open?: true} = data ->
          {{:ok, {:socket, state}}, %{data | listener_open?: false}}
      end)
    end

    def recv(socket, timeout), do: recv(socket, 0, timeout)

    def recv({:socket, state}, _len, _timeout) do
      Agent.get_and_update(state, fn
        %{script: [line | rest]} = data ->
          {{:ok, "#{line}\r\n"}, %{data | script: rest}}

        data ->
          {{:error, :closed}, data}
      end)
    end

    def send({:socket, state}, message) do
      Agent.update(state, fn data ->
        Map.update!(data, :sent, fn sent -> sent ++ [message] end)
      end)

      :ok
    end

    def controlling_process({:socket, state}, pid) do
      Agent.update(state, &Map.put(&1, :controlling_process, pid))
      :ok
    end

    def setopts(_socket, _opts), do: :ok

    def shutdown({:socket, state}, _how) do
      Agent.update(state, &Map.put(&1, :socket_closed?, true))
      :ok
    end

    def close({:listener, state}) do
      Agent.update(state, &Map.put(&1, :listener_open?, false))
      :ok
    end

    def close({:socket, state}) do
      Agent.update(state, &Map.put(&1, :socket_closed?, true))

      Agent.get(state, & &1.owner)
      |> notify_owner({:socket_closed, state})

      :ok
    end

    defp notify_owner(nil, _message), do: :ok

    defp notify_owner(owner, message) do
      Kernel.send(owner, message)
      :ok
    end

    def sent_transcript(state) do
      Agent.get(state, & &1.sent)
    end

    def controlling_process_called?(state) do
      Agent.get(state, &(not is_nil(&1.controlling_process)))
    end
  end

  describe "TcpServer with ConnectionHandler" do
    test "hands off accepted socket ownership to the handler process" do
      script = [
        "HELO client.example.com",
        "MAIL FROM:<sender@example.com>",
        "RCPT TO:<recipient@example.com>",
        "DATA",
        "Subject: Integration Test",
        "",
        "Hello from integration!",
        ".",
        "QUIT"
      ]

      {:ok, transport_state} = Transport.start_link(script)

      {:ok, server} =
        TcpServer.start_link(
          port: 2_540,
          transport: Transport,
          transport_opts: [state: transport_state, owner: self()],
          handler: Smtpserver.ConnectionHandler,
          handler_opts: [timeout: 50],
          max_connections: 1
        )

      on_exit(fn ->
        if Process.alive?(server), do: GenServer.stop(server)
      end)

      assert_receive {:socket_closed, ^transport_state}, 500

      refute Transport.sent_transcript(transport_state) == []
      assert Transport.controlling_process_called?(transport_state)
    end
  end
end
