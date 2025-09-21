defmodule Smtpserver.Core.SmtpCommandTest do
  use ExUnit.Case
  alias Smtpserver.Core.SmtpCommand

  describe "parse/1" do
    test "parses HELO command" do
      assert SmtpCommand.parse("HELO mail.example.com") == %{
               command: :helo,
               domain: "mail.example.com"
             }
    end

    test "parses HELO command with case insensitive" do
      assert SmtpCommand.parse("helo localhost") == %{
               command: :helo,
               domain: "localhost"
             }
    end

    test "parses HELO command with extra whitespace" do
      assert SmtpCommand.parse("  HELO   example.com  \r\n") == %{
               command: :helo,
               domain: "example.com"
             }
    end

    test "parses EHLO command" do
      assert SmtpCommand.parse("EHLO mail.example.com") == %{
               command: :ehlo,
               domain: "mail.example.com"
             }
    end

    test "parses EHLO command with case insensitive" do
      assert SmtpCommand.parse("ehlo localhost") == %{
               command: :ehlo,
               domain: "localhost"
             }
    end

    test "parses EHLO command with extra whitespace" do
      assert SmtpCommand.parse("  EHLO   example.com  \r\n") == %{
               command: :ehlo,
               domain: "example.com"
             }
    end

    test "handles EHLO without domain" do
      assert SmtpCommand.parse("EHLO") == %{
               command: :unknown,
               raw: "EHLO"
             }
    end

    test "parses MAIL FROM command with angle brackets" do
      assert SmtpCommand.parse("MAIL FROM:<sender@example.com>") == %{
               command: :mail_from,
               address: "sender@example.com"
             }
    end

    test "parses MAIL FROM command without angle brackets" do
      assert SmtpCommand.parse("MAIL FROM:sender@example.com") == %{
               command: :mail_from,
               address: "sender@example.com"
             }
    end

    test "parses RCPT TO command with angle brackets" do
      assert SmtpCommand.parse("RCPT TO:<recipient@example.com>") == %{
               command: :rcpt_to,
               address: "recipient@example.com"
             }
    end

    test "parses RCPT TO command without angle brackets" do
      assert SmtpCommand.parse("RCPT TO:recipient@example.com") == %{
               command: :rcpt_to,
               address: "recipient@example.com"
             }
    end

    test "parses DATA command" do
      assert SmtpCommand.parse("DATA") == %{command: :data}
    end

    test "parses QUIT command" do
      assert SmtpCommand.parse("QUIT") == %{command: :quit}
    end

    test "handles invalid email in MAIL FROM" do
      result = SmtpCommand.parse("MAIL FROM:<invalid-email>")
      assert result.command == :unknown
      assert String.contains?(result.raw, "MAIL FROM:")
    end

    test "handles invalid email in RCPT TO" do
      result = SmtpCommand.parse("RCPT TO:<invalid-email>")
      assert result.command == :unknown
      assert String.contains?(result.raw, "RCPT TO:")
    end

    test "handles unknown command" do
      assert SmtpCommand.parse("INVALID COMMAND") == %{
               command: :unknown,
               raw: "INVALID COMMAND"
             }
    end

    test "handles empty input" do
      result = SmtpCommand.parse("")
      assert result.command == :unknown
    end

    test "handles HELO without domain" do
      assert SmtpCommand.parse("HELO") == %{
               command: :unknown,
               raw: "HELO"
             }
    end
  end
end
