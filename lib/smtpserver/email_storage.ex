defmodule Smtpserver.EmailStorage do
  @moduledoc """
  Email storage boundary - handles file system operations.
  This is part of the Imperative Shell.
  """

  alias Smtpserver.Core.Email
  alias Jason
  alias UUID

  @type storage_result :: {:ok, String.t()} | {:error, atom()}

  @spec save(Email.t()) :: storage_result()
  def save(email) do
    storage_path = storage_path()
    file_path = Path.join(storage_path, "#{email.id}.json")

    with :ok <- File.mkdir_p(storage_path),
         serialized <- serialize_email(email),
         :ok <- File.write(file_path, serialized) do
      {:ok, file_path}
    else
      err -> err
    end
  end

  @spec load(String.t()) :: {:ok, Email.t()} | {:error, atom()}
  def load(email_id) do
    storage_path = storage_path()
    file_path = Path.join(storage_path, "#{email_id}.json")

    with {:ok, _} <- valid_email_id(email_id),
         {:ok, json_string} <- File.read(file_path),
         email <- deserialize_email(json_string) do
      {:ok, email}
    else
      {:error, :enoent} -> {:error, :not_found}
      err -> err
    end
  end

  defp valid_email_id(email_id) when is_binary(email_id) do
    with {:ok, _} <- UUID.info(email_id) do
      {:ok, email_id}
    else
      {:error, _} -> {:error, :invalid_id}
    end
  end

  defp valid_email_id(_), do: {:error, :invalid_id}

  @spec list_emails() :: {:ok, [String.t()]} | {:error, atom()}
  def list_emails do
    storage_path = storage_path()

    with {:ok, files} <- File.ls(storage_path) do
      valid_emails =
        files
        |> Enum.map(&Path.basename/1)
        |> Enum.map(&String.trim_trailing(&1, ".json"))
        |> Enum.filter(fn email_id ->
          match?({:ok, _}, valid_email_id(email_id))
        end)

      {:ok, valid_emails}
    else
      err -> err
    end
  end

  @spec storage_path() :: String.t()
  def storage_path do
    Application.get_env(:smtpserver, :email_storage_path, "/storage/emails")
  end

  @spec ensure_storage_dir() :: :ok | {:error, atom()}
  def ensure_storage_dir do
    File.mkdir_p(storage_path())
  end

  defp serialize_email(email) do
    email
    |> Map.from_struct()
    |> Map.update!(:received_at, &DateTime.to_iso8601/1)
    |> Jason.encode!()
  end

  defp deserialize_email(json_string) do
    with {:ok, decoded} <- Jason.decode(json_string, keys: :atoms),
         {:ok, updated_map} <- update_received_at(decoded) do
      struct(Email, updated_map)
    else
      err -> err
    end
  end

  defp update_received_at(map) do
    with {:ok, datetime, _} <- DateTime.from_iso8601(map.received_at) do
      {:ok, Map.put(map, :received_at, datetime)}
    else
      err -> err
    end
  end
end
