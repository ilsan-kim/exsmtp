defmodule Smtpserver.SmtpHandler do
  @moduledoc """
  SMTP protocol handler - orchestrates Core modules and handles SMTP responses.
  This is part of the Imperative Shell.
  """

  alias Smtpserver.Core.{SmtpSession, SmtpCommand, Email}
  alias Smtpserver.EmailStorage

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
       {success_code(SmtpCommand.parse(line)), parse_message("OK", SmtpCommand.parse(line))}}
    else
      {:error, reason} -> {%{}, {500, reason}}
    end
  end

  defp success_code(%{command: command}) do
    case command do
      :helo -> 250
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

  defp parse_message(_, %{command: :data}) do
    "End data with <CR><LF>.<CR><LF>"
  end

  defp parse_message(message, _) do
    message
  end

  @spec handle_data_line(handler_state(), String.t()) :: {handler_state(), smtp_response() | nil}
  def handle_data_line(handler, ".") do
    with {:ok, _file_path} <- save_email(handler) do
      {reset_handler(handler), {250, "Message accepted"}}
    else
      {:error, reason} -> {reset_handler(handler), {554, "Error saving email: #{reason}"}}
    end
  end

  def handle_data_line(handler, line) do
    updated_handler =
      handler
      |> Map.put(
        :data_buffer,
        parse_data_line(Map.get(handler, :data_buffer, ""), line)
      )

    {updated_handler, nil}
  end

  @spec reset_handler(handler_state()) :: handler_state()
  defp reset_handler(handler) do
    handler
    |> Map.put(:data_buffer, "")
    |> put_in([:session, :state], :greeted)
  end

  @spec parse_data_line(String.t(), String.t()) :: String.t()
  defp parse_data_line("", line), do: parse_dot(line)
  defp parse_data_line(data_buffer, line), do: data_buffer <> "\r\n" <> parse_dot(line)

  defp parse_dot(".." <> rest), do: ".#{rest}"
  defp parse_dot(line), do: line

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

  defp save_email(handler) do
    email = Email.from_session(handler.session, handler.data_buffer)
    EmailStorage.save(email)
  end

  defp smtp_response(code, message) do
    {code, message}
  end
end
