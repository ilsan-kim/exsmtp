defmodule Smtpserver.ConnectionHandlerTest do
  use ExUnit.Case, async: true

  alias Smtpserver.ConnectionHandler
  alias Smtpserver.SmtpHandler

  defmodule FakeTransport do
    @moduledoc false

    def start_link(lines) do
      Agent.start_link(fn -> %{lines: lines, sent: [], closed: false} end)
    end

    def controlling_process(_socket, _pid), do: :ok

    def setopts(_socket, _opts), do: :ok

    def shutdown(_socket, _mode), do: :ok

    def recv(socket, _timeout) do
      Agent.get_and_update(socket, fn
        %{lines: [line | rest]} = state -> {{:ok, line}, %{state | lines: rest}}
        state -> {{:error, :closed}, state}
      end)
    end

    def recv(socket, _length, timeout), do: recv(socket, timeout)

    def send(socket, message) do
      Agent.update(socket, fn %{sent: sent} = state ->
        %{state | sent: sent ++ [message]}
      end)

      :ok
    end

    def close(socket) do
      Agent.update(socket, fn state ->
        %{state | lines: [], closed: true}
      end)

      :ok
    end

    def sent(socket) do
      Agent.get(socket, & &1.sent)
    end
  end

  describe "serve/2" do
    test "sends greeting and processes standard SMTP commands in order" do
      script = [
        {:command, "HELO client.example.com"},
        {:command, "MAIL FROM:<sender@example.com>"},
        {:command, "RCPT TO:<recipient@example.com>"},
        {:command, "QUIT"}
      ]

      {:ok, socket} = FakeTransport.start_link(script_to_lines(script))

      assert :ok = ConnectionHandler.serve(socket, transport: FakeTransport)

      assert FakeTransport.sent(socket) == expected_transcript(script)
    end

    test "handles DATA mode including dot-stuffed lines and end of data marker" do
      script = [
        {:command, "EHLO client.example.com"},
        {:command, "MAIL FROM:<sender@example.com>"},
        {:command, "RCPT TO:<recipient@example.com>"},
        {:command, "DATA"},
        {:data, "Subject: Test message"},
        {:data, ""},
        {:data, "..This line starts with a dot"},
        {:data, "Actual message body"},
        {:data, "."},
        {:command, "QUIT"}
      ]

      {:ok, socket} = FakeTransport.start_link(script_to_lines(script))

      assert :ok = ConnectionHandler.serve(socket, transport: FakeTransport)

      assert FakeTransport.sent(socket) == expected_transcript(script)
    end
  end

  defp script_to_lines(script) do
    Enum.map(script, fn {_kind, line} -> "#{line}\r\n" end)
  end

  defp expected_transcript(script) do
    greeting = SmtpHandler.greeting() |> SmtpHandler.format_response()

    {_handler, responses} =
      Enum.reduce(script, {SmtpHandler.new(), [greeting]}, fn
        {:command, line}, {handler, acc} ->
          {next_handler, response} = SmtpHandler.handle_line(handler, line)
          formatted = SmtpHandler.format_response(response)
          {next_handler, acc ++ [formatted]}

        {:data, line}, {handler, acc} ->
          {next_handler, maybe_response} = SmtpHandler.handle_data_line(handler, line)

          acc =
            case maybe_response do
              nil -> acc
              response -> acc ++ [SmtpHandler.format_response(response)]
            end

          {next_handler, acc}
      end)

    responses
  end
end
