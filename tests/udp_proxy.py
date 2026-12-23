"""真实 UDP 层面的弱网代理：延迟、抖动（会乱序）、成串丢包、重复包。
用法：udp_proxy.py 监听端口 目标端口 延迟ms 抖动ms 丢包率 运行秒数"""
import heapq, random, select, socket, sys, time
port, dst = int(sys.argv[1]), int(sys.argv[2])
lag, jit, loss, secs = map(float, sys.argv[3:7])
front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
front.bind(('127.0.0.1', port))
up, back = {}, {}            # 玩家地址 -> 上行套接字；反查
q, n, sent, lost, bad = [], 0, 0, 0, {}
end = time.time() + secs
while time.time() < end:
    now = time.time()
    wait = max(0, min(.01, q[0][0] - now)) if q else .01
    for s in select.select([front, *back], [], [], wait)[0]:
        try:
            d, a = s.recvfrom(65535)
        except ConnectionError:
            continue
        if s is front:
            if a not in up:
                u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                u.bind(('127.0.0.1', 0))
                up[a] = u
                back[u] = a
            out, to = up[a], ('127.0.0.1', dst)
        else:
            out, to = front, back[s]
        now = time.time()
        # 丢包成串出现：平均每次断 40 毫秒
        if now < bad.get(to, 0) or random.random() < loss * .3:
            if now >= bad.get(to, 0):
                bad[to] = now + random.expovariate(1 / .04)
            lost += 1
            continue
        for _ in range(2 if random.random() < .01 else 1):
            n += 1
            heapq.heappush(q, (now + (lag + random.random() * jit) / 1000, n, out, to, d))
    while q and q[0][0] <= time.time():
        _, _, out, to, d = heapq.heappop(q)
        try:
            out.sendto(d, to)
            sent += 1
        except ConnectionError:
            pass
print(f'代理转发 {sent} 丢弃 {lost}（{100 * lost / max(1, sent + lost):.1f}%）玩家 {len(up)}')
