defmodule Smtpserver.SmtpHandler do
  @moduledoc """
  SMTP protocol handler - orchestrates Core modules and handles SMTP responses.
  This is part of the Imperative Shell.
  """

  alias Smtpserver.Core.{SmtpSession, SmtpCommand}

  @type smtp_response :: {integer(), String.t() | [String.t()]}
  @type handler_state :: %{
          session: SmtpSession.session(),
          data_buffer: String.t()
        }

  @spec new() :: handler_state()
  def new do
    %{
      session: SmtpSession.new(),
      data_buffer: ""
    }
  end

  @spec handle_line(handler_state(), String.t()) :: {handler_state(), smtp_response()}
  def handle_line(state, line) do
    with {:ok, new_session} <- SmtpSession.handle_command(state.session, SmtpCommand.parse(line)) do
      state = state |> Map.put(:session, new_session)

      {state,
       {success_codel(SmtpCommand.parse(line)), parse_message("OK", SmtpCommand.parse(line))}}
    else
      {:error, reason} -> {%{}, {500, reason}}
    end
  end

  defp success_codel(%{command: command}) do
    case command do
      :ehlo -> 250
      :mail_from -> 250
      :rcpt_to -> 250
      :data -> 354
      :quit -> 221
      _ -> 500
    end
  end

  @spec parse_message(String.t(), SmtpCommand.t()) :: [String.t()] | String.t()
  defp parse_message(_, %{command: :ehlo, domain: domain}) do
    max_size = Application.get_env(:smtpserver, :smtp_max_size, 52_428_800)

    ["Hello #{domain}", "SIZE #{max_size}", "8BITMIME", "HELP"]
  end

  defp parse_message(message, _) do
    message
  end

  @spec handle_data_line(handler_state(), String.t()) :: {handler_state(), smtp_response() | nil}
  def handle_data_line(_state, _line) do
    # TODO: Handle email data collection (during DATA command)
    {%{}, nil}
  end

  @spec greeting() :: smtp_response()
  def greeting do
    {220, "localhost SMTP server ready"}
  end

  @spec format_response(smtp_response()) :: String.t()
  def format_response({code, message}) when is_binary(message), do: "#{code} #{message}\r\n"
  def format_response({code, []}), do: "#{code} \r\n"

  # multiline 케이스에 대해서
  # 마지막 줄 제외하고는 "{코드}-{메시지}\r\n"
  # 마지막 줄은 "{코드 메시지}\r\n"
  # 형태로 처리해야한다.
  # ex.
  # 250-Hello client.example.com\r\n
  # 250-SIZE 52428800\r\n
  # 250-8BITMIME\r\n
  # 250 HELP\r\n
  def format_response({code, messages}) when is_list(messages) do
    separators = List.duplicate("-", length(messages) - 1) ++ [" "]

    messages
    |> Enum.zip(separators)
    |> Enum.map(fn {msg, sep} -> "#{code}#{sep}#{msg}\r\n" end)
    |> Enum.join()
  end

  # Private helper functions to implement
  defp handle_command(_state, _command) do
    # TODO: Handle parsed SMTP command
    # Should return different responses for HELO vs EHLO:
    # HELO: {250, "Hello domain"}
    # EHLO: {250, ["Hello domain", "SIZE 52428800", "8BITMIME", "HELP"]}
    {%{}, {500, "Not implemented"}}
  end

  defp save_email(_state) do
    # TODO: Save completed email using EmailStorage
    {:error, :not_implemented}
  end

  defp smtp_response(code, message) do
    {code, message}
  end
end
