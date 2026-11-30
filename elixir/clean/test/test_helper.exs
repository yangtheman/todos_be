# Redis adapter tests run only when a Redis server answers at REDIS_URL.
redis_url = System.get_env("REDIS_URL", "redis://localhost:6380")

redis_up? =
  with {:ok, conn} <- Redix.start_link(redis_url, sync_connect: true, exit_on_disconnection: true),
       {:ok, "PONG"} <- Redix.command(conn, ["PING"]) do
    Redix.stop(conn)
    true
  else
    _ -> false
  end

ExUnit.start(exclude: if(redis_up?, do: [], else: [:redis]))
