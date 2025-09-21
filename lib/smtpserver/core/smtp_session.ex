defmodule Smtpserver.Core.SmtpSession do
  @moduledoc """
  SMTP session state management for core business logic.
  Pure functions only - no side effects.
  """

  alias Smtpserver.Core.SmtpCommand

  @type state :: :connected | :greeted | :mail_from | :rcpt_to | :data | :finished

  @type session :: %{
          state: state(),
          client_domain: String.t() | nil,
          mail_from: String.t() | nil,
          rcpt_to: [String.t()],
          data: String.t() | nil
        }

  @type transition_result ::
          {:ok, session()}
          | {:error, :invalid_transition}
          | {:error, :invalid_command}

  @spec new() :: session()
  def new do
    %{
      state: :connected,
      client_domain: nil,
      mail_from: nil,
      rcpt_to: [],
      data: nil
    }
  end

  @spec handle_command(session(), SmtpCommand.t()) :: transition_result()
  def handle_command(session, %{command: :helo, domain: domain}) do
    with true <- valid_transition?(session.state, %{command: :helo}) do
      session =
        session
        |> Map.put(:client_domain, domain)
        |> Map.put(:state, :greeted)

      {:ok, session}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  def handle_command(session, %{command: :ehlo, domain: domain}) do
    with true <- valid_transition?(session.state, %{command: :ehlo}) do
      session =
        session
        |> Map.put(:client_domain, domain)
        |> Map.put(:state, :greeted)

      {:ok, session}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  def handle_command(session, %{command: :mail_from, address: address}) do
    with true <- valid_transition?(session.state, %{command: :mail_from}) do
      session =
        session
        |> Map.put(:mail_from, address)
        |> Map.put(:state, :mail_from)

      {:ok, session}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  def handle_command(session, %{command: :rcpt_to, address: address}) do
    with true <- valid_transition?(session.state, %{command: :rcpt_to}) do
      session =
        session
        |> Map.put(:rcpt_to, [address | session.rcpt_to])
        |> Map.put(:state, :rcpt_to)

      {:ok, session}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  # rcpt_to command needs an address
  def handle_command(_, %{command: :rcpt_to}), do: {:error, :invalid_command}

  def handle_command(session, %{command: :data}) do
    with true <- valid_transition?(session.state, %{command: :data}) do
      session =
        session
        |> Map.put(:state, :data)

      {:ok, session}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  def handle_command(session, %{command: :quit}) do
    with true <- valid_transition?(session.state, %{command: :quit}) do
      {:ok, %{state: :finished}}
    else
      _ -> {:error, :invalid_transition}
    end
  end

  def handle_command(_, _) do
    {:error, :invalid_command}
  end

  @spec valid_transition?(state(), SmtpCommand.t()) :: boolean()
  def valid_transition?(:connected, %{command: :helo}), do: true
  def valid_transition?(:connected, %{command: :ehlo}), do: true
  def valid_transition?(:connected, %{command: :quit}), do: true
  def valid_transition?(:connected, _), do: false
  def valid_transition?(:greeted, %{command: :mail_from}), do: true
  def valid_transition?(:greeted, %{command: :quit}), do: true
  def valid_transition?(:greeted, _), do: false
  def valid_transition?(:mail_from, %{command: :rcpt_to}), do: true
  def valid_transition?(:mail_from, %{command: :mail_from}), do: true
  def valid_transition?(:mail_from, %{command: :quit}), do: true
  def valid_transition?(:mail_from, _), do: false
  def valid_transition?(:rcpt_to, %{command: :data}), do: true
  def valid_transition?(:rcpt_to, %{command: :rcpt_to}), do: true
  def valid_transition?(:rcpt_to, %{command: :quit}), do: true
  def valid_transition?(:rcpt_to, _), do: false
  def valid_transition?(:data, %{command: :quit}), do: true
  def valid_transition?(:data, _), do: false

  @spec ready_for_data?(session()) :: boolean()
  # if rcpt_to and mail_fromis not empty
  def ready_for_data?(%{rcpt_to: [_], mail_from: mail_from}) when is_binary(mail_from), do: true
  def ready_for_data?(_session), do: false
end
