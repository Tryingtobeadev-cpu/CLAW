# Ape Tag VR (multiplayer)

Gorilla Tag style VR game for **Godot 4.3+** (OpenXR - Quest standalone or PCVR). **VR only.**
Real multiplayer through a **dedicated server** (a headless copy of this same project), with
server-side game logic and anti-cheat.

```
 Quest / PCVR  ---- UDP 7777 ---->  Dedicated server (VPS or your PC)
 (movement is simulated locally,     * validates every movement packet (anti-cheat)
  sent ~30x/sec)                     * decides ALL tags / roles / timers / rounds
                                     * runs bots to fill empty slots (8 gorillas per round)
```

GitHub only hosts the code. The server has to run somewhere that stays on: a cheap VPS (about $5/mo),
a spare PC, or your own PC while friends join.

## Game

**Lobby:** a shared hub. Walk into a portal to *vote* for a mode. The round starts 15 s after the first
vote (5 s once everyone has voted). Most votes wins (ties are random). Everyone in the lobby joins the round,
and bots fill up to 8 gorillas. Players who join mid-round wait in the lobby for the next one.

| Mode | |
|---|---|
| **Regular** | One gorilla is IT (red). Anyone IT tags becomes IT. Survive 120 s. |
| **Be The Monster** | One random *player* is the monster (bigger hands, longer reach, stronger launches). Survivors get a 10 s head start. Monster has 100 s to catch everyone. Caught survivors are frozen. |
| **Hide and Seek** | A quarter of the gorillas are seekers, frozen on the center pad for 25 s. Found hiders become seekers. Hide for 120 s to win. Seekers are only sent a hider's position when they can actually see them. |

**Controls:** push your hands into surfaces to move, swing to run, let go to launch.
Right stick = snap turn. Left Y / Menu = leave the round back to the lobby. Wrist display (left hand) shows status.

## Run the server

```bash
./run_server.sh               # Linux/macOS     (run_server.bat on Windows)
./run_server.sh --port=7778   # other port
./run_server.sh --ac=log      # anti-cheat observe-only (see below)
```
Needs Godot 4.3+ on the machine (`GODOT=/path/to/godot ./run_server.sh` if it isn't on PATH).
**Open UDP port 7777** in the firewall / router / cloud security group. On a VPS, run it under `systemd`
or `tmux` so it survives logouts.

## Point the game at your server

Edit `SERVER_ADDRESS` and `SERVER_PORT` at the top of `scripts/config.gd`, then export.
(A headset can't type, so this is baked in. Other options: `user://server_config.cfg`, or
`-- --connect=host:port` on PCVR.) Your name defaults to `Ape####`; set it in `user://server_config.cfg`:

```ini
[player]
name="YourName"
```

**Quest export:** same steps as before (OpenXR Vendors plugin, Gradle build, XR Mode = OpenXR) **plus
enable the *Internet* permission** in the Android export preset, or it can't connect.
Bump `Config.PROTOCOL` whenever you change the network format; mismatched clients are refused with a message.

To test alone, run the server on your PC and connect with `-- --connect=127.0.0.1:7777`
(a one-player round is you + 7 bots).

## Anti-cheat

Movement has to be simulated on the client for VR to feel right, so the server **never trusts it**.
Tagging, roles, timers and rounds are 100% server-side, so a client can't claim a tag.
Every ~33 ms the server checks the player's packet against the same world geometry the clients use:

| Check | Catches |
|---|---|
| Packet shape / NaN / range, message-rate limit | malformed packets, flooding |
| Speed budget (token bucket) | teleporting, speed hacks (tolerates lag bursts) |
| Sustained horizontal speed | slow-ramped speed hacks |
| Ray from last to new position | walking through walls |
| Head inside solid for 0.4 s | noclip |
| Ballistic height bound when nothing is touching you | flying, low-gravity, hovering |
| Hands clamped to 1.5 m of the head | long-arm tag reach |
| Frozen players pinned to their spot | ignoring freezes / head-start timers |
| Hide and Seek visibility culling | wall-hack/ESP for seekers |

Violations rubber-band you to your last good spot and add to a *suspicion* score that decays over time.
Reach 10 and you're kicked and IP-banned for 10 minutes (`user://bans.cfg` on the server). All constants
are at the top of `scripts/anticheat.gd` and `scripts/game_server.gd`.

**Tune it before you enforce it:** run `./run_server.sh --ac=log`, play normally in VR, and check the console for
`[AC]` lines. If your normal play triggers them, loosen the relevant constant. The thresholds were tested
with simulated players, not real VR physics.

### What this can't do (be realistic)

- A modified client can still push inside the limits: ~13 m/s sustained, hands at max reach, stalling in the
  air a moment. Limits shrink the advantage, they don't remove it.
- Outside Hide and Seek, everyone's position is public, so there's no protection against seeing through walls.
- There's no way to verify the game binary on a headset (no kernel anti-cheat on Quest).
- Traffic is not encrypted (plain ENet), and the server has no protection against network-level DDoS.
  Use your host's firewall and DDoS options if you go public.
- Bans are per IP, which a determined cheater can dodge.

## Dev tools (`tools/`)

```bash
# headless fake players, for testing the server without VR:
godot --headless --xr-mode off --path . --script tools/test_client.gd -- \
      --connect=127.0.0.1:7777 --behavior=walker --portal=0
#   behaviors: walker | cheat_speed | cheat_fly | cheat_reach | cheat_wall | cheat_nan | flood
# the real client code path (VRPlayer, networking, puppets) without a headset:
godot --headless --xr-mode off --path . --script tools/client_smoke.gd -- --connect=127.0.0.1:7777
```

## Code map

```
scripts/main.gd          boots as server (--server) or VR client
scripts/config.gd        server address, protocol version, player caps
scripts/net.gd           every RPC (c_* client->server, s_* server->client)
scripts/game_server.gd   connections, bans, lobby voting, rounds, snapshots
scripts/anticheat.gd     movement validation
scripts/net_player_agent.gd  server-side record of a human (validated state only)
scripts/mode_*.gd        round logic (server only);  bot.gd = server-side AI
scripts/game_client.gd   sends state, applies snapshots     puppet.gd = other players' bodies
scripts/vr_player.gd     Gorilla Tag locomotion, hands, wrist HUD
scripts/lobby.gd, arena.gd   world geometry (built in code; identical on server and clients)
```
