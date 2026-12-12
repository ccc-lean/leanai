#!/usr/bin/env python3
"""gym_bridge.py：Gymnasium 環境的 JSON 行協定伺服器，供 Lean 的 `World.Gym` 使用。

每行一個請求（stdin），每行一個回應（stdout）。請求格式：
  {"op": "make",  "id": "Walker2d-v5", "options": {...}, "seed": 1}
  {"op": "reset", "seed": null}
  {"op": "step",  "action": 3}            （離散）或 [0.1, -0.4, ...]（連續）
  {"op": "render"}                    （human 模式下顯示視窗）
  {"op": "close"}
回應：{"ok": true, ...} 或 {"ok": false, "error": "..."}

環境由 Python 的 Gymnasium 實作（MuJoCo、ALE 等），本檔只負責搬運資料。
需要的套件：gymnasium、mujoco（Walker2d／Humanoid）、ale-py（Pong）。
"""
import json
import os
import sys

import numpy as np
import gymnasium as gym

try:
    import ale_py  # noqa: F401  註冊 ALE（Atari）環境，例如 Pong
except ImportError:
    pass

# ALE 等 C 層會直接寫到 fd 1（stdout），會汙染協定。
# 先複製一份給協定使用，再把 fd 1 導向 stderr。
PROTO = os.fdopen(os.dup(1), "w", buffering=1)
os.dup2(2, 1)

BIG = 1e30  # JSON 無法表示 inf，邊界截到 ±1e30


def send(obj):
    PROTO.write(json.dumps(obj) + "\n")
    PROTO.flush()


def space_json(sp):
    if isinstance(sp, gym.spaces.Discrete):
        return {"type": "discrete", "n": int(sp.n)}
    if isinstance(sp, gym.spaces.Box):
        return {
            "type": "box",
            "shape": [int(d) for d in sp.shape],
            "low": np.clip(sp.low, -BIG, BIG).ravel().tolist(),
            "high": np.clip(sp.high, -BIG, BIG).ravel().tolist(),
        }
    raise ValueError(f"不支援的動作空間：{sp}")


def flat(x):
    return np.asarray(x).ravel().tolist()


env = None
action_is_discrete = False


def handle(req):
    global env, action_is_discrete
    op = req["op"]
    if op == "make":
        if env is not None:
            env.close()
        env = gym.make(req["id"], **req.get("options", {}))
        action_is_discrete = isinstance(env.action_space, gym.spaces.Discrete)
        obs, _ = env.reset(seed=req.get("seed"))
        return {"ok": True,
                "action_space": space_json(env.action_space),
                "obs_shape": [int(d) for d in np.shape(obs)],
                "obs": flat(obs)}
    if env is None:
        raise RuntimeError("尚未建立環境（請先送 make）")
    if op == "reset":
        obs, _ = env.reset(seed=req.get("seed"))
        return {"ok": True, "obs": flat(obs)}
    if op == "step":
        a = req["action"]
        if action_is_discrete:
            act = int(a)
        else:
            act = np.asarray(a, dtype=env.action_space.dtype).reshape(env.action_space.shape)
        obs, reward, terminated, truncated, _ = env.step(act)
        return {"ok": True, "obs": flat(obs), "reward": float(reward),
                "terminated": bool(terminated), "truncated": bool(truncated)}
    if op == "render":
        env.render()
        return {"ok": True}
    if op == "close":
        if env is not None:
            env.close()
            env = None
        return {"ok": True}
    raise ValueError(f"未知的 op：{op}")


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        op = None
        try:
            req = json.loads(line)
            op = req.get("op")
            resp = handle(req)
        except Exception as e:  # 把錯誤回給 Lean，而不是讓伺服器結束
            resp = {"ok": False, "error": f"{type(e).__name__}: {e}"}
        send(resp)
        if op == "close" and resp.get("ok"):
            break


if __name__ == "__main__":
    main()
