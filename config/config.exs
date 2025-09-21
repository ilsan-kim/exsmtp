import Config

config :smtpserver, :email_storage_path, "storage/emails"
# 50MB
config :smtpserver, :smtp_max_size, 52_428_800

import_config "#{config_env()}.exs"
