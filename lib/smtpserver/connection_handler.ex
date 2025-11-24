defmodule Smtpserver.ConnectionHandler do
  @moduledoc """
  단일 TCP 연결을 담당하는 경량 프로세스.
  """
  alias Smtpserver.SmtpHandler
  require Logger

  @type socket :: term()
  @type transport :: module()

  @spec serve(socket(), keyword()) :: :ok
  def serve(socket, opts \\ []) do
    # for test
    transport = Keyword.get(opts, :transport, :gen_tcp)
    timeout = Keyword.get(opts, :timeout, 30_000)

    handler = SmtpHandler.new()

    try do
      send_response(transport, socket, SmtpHandler.greeting())
      loop_commands(socket, transport, handler, timeout)
    after
      safe_close(transport, socket)
    end
  end

  defp loop_commands(socket, transport, handler, timeout) do
    case recv_line(transport, socket, timeout) do
      {:ok, line} ->
        {next_handler, response} = SmtpHandler.handle_line(handler, line)
        send_response(transport, socket, response)

        session_state = get_state(next_handler)

        cond do
          session_state == :data ->
            loop_data(socket, transport, next_handler, timeout)

          session_state == :finished ->
            :ok

          true ->
            loop_commands(socket, transport, next_handler, timeout)
        end

      {:error, :closed} ->
        :ok

      {:error, reason} ->
        Logger.warning("recv error: #{inspect(reason)}")
        :ok
    end
  end

  defp loop_data(socket, transport, handler, timeout) do
    case recv_line(transport, socket, timeout) do
      {:ok, line} ->
        {next_handler, maybe_response} = SmtpHandler.handle_data_line(handler, line)
        send_response(transport, socket, maybe_response)

        session_state = get_state(next_handler)

        cond do
          session_state == :data ->
            loop_data(socket, transport, next_handler, timeout)

          true ->
            loop_commands(socket, transport, next_handler, timeout)
        end

      {:error, :closed} ->
        :ok

      {:error, reason} ->
        Logger.warning("recv error: #{inspect(reason)}")
        :ok
    end
  end

  defp recv_line(transport, socket, timeout) do
    case transport.recv(socket, 0, timeout) do
      {:ok, line} -> {:ok, String.trim_trailing(line, "\r\n")}
      {:error, reason} -> {:error, reason}
    end
  end

  defp send_response(_transport, _socket, nil), do: :ok

  defp send_response(transport, socket, response) do
    formatted = SmtpHandler.format_response(response)
    transport.send(socket, formatted)
  end

  defp get_state(%{session: %{state: state}}), do: state

  defp safe_close(transport, socket) do
    _ = transport.shutdown(socket, :read_write)
    _ = transport.close(socket)
    :ok
  end
end
