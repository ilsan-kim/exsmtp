defmodule Smtpserver.Core.SmtpCommand do
  @moduledoc """
  SMTP command parsing and validation for core business logic.
  Pure functions only - no side effects.
  """

  @type helo :: %{command: :helo, domain: String.t()}
  @type ehlo :: %{command: :ehlo, domain: String.t()}
  @type mail_from :: %{command: :mail_from, address: String.t()}
  @type rcpt_to :: %{command: :rcpt_to, address: String.t()}
  @type data :: %{command: :data}
  @type quit :: %{command: :quit}
  @type unknown :: %{command: :unknown, raw: String.t()}

  @type t :: helo() | ehlo() | mail_from() | rcpt_to() | data() | quit() | unknown()

  @spec parse(String.t()) :: t
  def parse(raw_line) do
    line_string =
      raw_line
      |> String.trim()
      |> String.downcase()

    cond do
      String.starts_with?(line_string, "helo") ->
        args = String.split(line_string, " ")

        with true <- validate_args("HELO", args) do
          parse_command("HELO", args)
        else
          _ -> parse_command("UNKNOWN", [raw_line])
        end

      String.starts_with?(line_string, "ehlo") ->
        args = String.split(line_string, " ")

        with true <- validate_args("EHLO", args) do
          parse_command("EHLO", args)
        else
          _ -> parse_command("UNKNOWN", [raw_line])
        end

      String.starts_with?(line_string, "mail") ->
        args = String.split(line_string, ":")

        with true <- validate_args("MAIL", args) do
          parse_command("MAIL", args)
        else
          _ -> parse_command("UNKNOWN", [raw_line])
        end

      String.starts_with?(line_string, "rcpt") ->
        args = String.split(line_string, ":")

        with true <- validate_args("RCPT", args) do
          parse_command("RCPT", args)
        else
          _ -> parse_command("UNKNOWN", [raw_line])
        end

      String.starts_with?(line_string, "data") ->
        parse_command("DATA", [])

      String.starts_with?(line_string, "quit") ->
        parse_command("QUIT", [])

      true ->
        parse_command("UNKNOWN", [raw_line])
    end
  end

  @spec parse_command(String.t(), [String.t()]) :: t()
  defp parse_command("HELO", [_]) do
    %{command: :helo, domain: ""}
  end

  defp parse_command("HELO", args) do
    %{command: :helo, domain: extract_from_args(List.last(args))}
  end

  defp parse_command("EHLO", [_]) do
    %{command: :ehlo, domain: ""}
  end

  defp parse_command("EHLO", args) do
    %{command: :ehlo, domain: extract_from_args(List.last(args))}
  end

  defp parse_command("MAIL", args) do
    address =
      extract_from_args(List.last(args))
      |> trim_email()

    case validate_email(address) do
      true -> %{command: :mail_from, address: address}
      false -> %{command: :unknown, raw: "MAIL FROM: #{Enum.join(args)}"}
    end
  end

  defp parse_command("RCPT", args) do
    address =
      extract_from_args(List.last(args))
      |> trim_email()

    case validate_email(address) do
      true -> %{command: :rcpt_to, address: address}
      false -> %{command: :unknown, raw: "RCPT TO: #{Enum.join(args)}"}
    end
  end

  defp parse_command("DATA", _args) do
    %{command: :data}
  end

  defp parse_command("QUIT", _args) do
    %{command: :quit}
  end

  defp parse_command(_, args) do
    raw_line = Enum.join(args, " ")
    %{command: :unknown, raw: raw_line}
  end

  @spec trim_email(String.t()) :: String.t()
  defp trim_email(email) do
    email
    |> String.trim_leading("<")
    |> String.trim_trailing(">")
  end

  @spec validate_args(String.t(), [String.t()]) :: boolean()
  defp validate_args(command, args) do
    with true <- validate_args_length(command, length(args)),
         true <- validate_args_value(command, args) do
      true
    else
      _ -> false
    end
  end

  @spec validate_args_length(String.t(), integer()) :: boolean()
  defp validate_args_length(command, len) do
    case command do
      "HELO" -> len > 1
      "EHLO" -> len > 1
      "MAIL" -> len > 1
      "RCPT" -> len > 1
      "DATA" -> true
      "QUIT" -> true
      _ -> true
    end
  end

  defp validate_args_value(command, args) do
    case command do
      "MAIL" -> List.last(args) |> trim_email |> validate_email
      "RCPT" -> List.last(args) |> trim_email |> validate_email
      _ -> true
    end
  end

  @spec validate_email(String.t()) :: boolean()
  defp validate_email(email) do
    Regex.match?(~r/^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,4}$/, email)
  end

  @spec extract_from_args([String.t()]) :: String.t()

  defp extract_from_args(arg) when is_binary(arg) do
    arg
  end

  defp extract_from_args(_) do
    ""
  end
end
