#!/usr/bin/env python3
"""敌人与队员喊话的录音：用开源语音合成 Kokoro（中文 v1.1，Apache-2.0）念出来，再处理成喊叫的声音。

    pip install sherpa-onnx numpy          # 另需 ffmpeg
    下载 https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_1.tar.bz2 并解压
    python3 tools/voice/gen_voice.py 模型目录 [语音识别模型目录 [只做哪些台词]]

输出 assets/sfx/vo_嗓音_台词_序号.ogg（单声道 22 kHz）。给了识别模型（sherpa-onnx 的 paraformer 中文）时
会把每句再听写一遍，听错的换个语速重念，挑最像的一版。模型不进仓库。"""
import difflib, os, subprocess, sys
import numpy as np

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "sfx")
# 嗓音 -> (说话人, 语速, 变调, 失真量)。1-3 普通敌人，4 屠夫（低沉），5 老鹰（冷淡，不喊）
WHO = {1: (58, 1.15, 1.06, 1.5), 2: (78, 1.25, 1.04, 1.5), 3: (98, 1.2, 1.05, 1.5), 4: (68, 1.12, .87, 1.9), 5: (60, 1.0, .97, .6),
	6: (63, 1.15, 1.03, 1.0), 7: (90, 1.25, 1.03, 1.0), 8: (87, 1.25, 1.02, 1.0)}      # 6-8 小队队员
# 与 scripts/voice.gd 的 LINES 对应：台词 -> (哪些嗓音, 几种说法)
ALL = (1, 2, 3)
MATES = (6, 7, 8)
LINES = {
	"spot": (ALL, ["发现敌人！", "在那边！", "这里有人！"]),
	"nade": (ALL, ["吃我一雷！", "扔雷了！"]),
	"reload": (ALL, ["掩护我，换弹！"]),
	"down": (ALL, ["倒了一个！", "我们的人倒了！"]),
	"push": (ALL, ["压上去！", "别让他们跑了！"]),
	"press": (ALL, ["压住他！", "别让他露头！"]),
	"flank": (ALL, ["我从侧面绕！", "包抄他们！"]),
	"hurt": (ALL, ["我中弹了！", "往后撤！"]),
	"wall": (ALL, ["炸墙！退后！", "把墙炸开！"]),
	"call": ((1,), ["呼叫增援！", "快派人来！"]),
	"called": ((1,), ["增援马上到！"]),
	"block": ((2,), ["就这点本事？", "推上去！"]),
	"laser": ((3,), ["看到你了。"]),
	"courier": ((1,), ["快走！"]),
	"boss_tu": ((4,), ["过来啊！", "就凭你们？", "我还没倒下！", "都给我上！"]),
	"boss_ying": ((5,), ["别动。", "换个地方。", "你跑不掉。"]),
	"m_brief": (MATES, ["准备好了，走吧。"]),
	"m_see": (MATES, ["前面有敌人！", "发现敌人！", "那边有人！"]),
	"m_chief": (MATES, ["看到目标了！"]),
	"m_kill": (MATES, ["放倒一个。", "解决了。", "倒了一个。"]),
	"m_down": (MATES, ["我倒了！"]),
	"m_lost": (MATES, ["有人倒了，快去救人！"]),
	"m_save": (MATES, ["撑住，我来救你！"]),
	"m_thanks": (MATES, ["谢了，兄弟！"]),
	"m_defuse": (MATES, ["我来拆，掩护我！"]),
	"m_reload": (MATES, ["换弹，掩护我！"]),
	"m_nade": (MATES, ["扔雷了，小心！"]),
	"m_roger": (MATES, ["收到！", "明白！"]),
	"m_go": (MATES, ["马上过去！"]),
	"m_clear": (MATES, ["这边安全了。"]),
	"m_leave": (MATES, ["该撤了！"]),
}


def tts(d):
	import sherpa_onnx as so
	k = so.OfflineTtsKokoroModelConfig(model=f"{d}/model.int8.onnx", voices=f"{d}/voices.bin", tokens=f"{d}/tokens.txt",
		data_dir=f"{d}/espeak-ng-data", lexicon=f"{d}/lexicon-us-en.txt,{d}/lexicon-zh.txt")
	return so.OfflineTts(so.OfflineTtsConfig(model=so.OfflineTtsModelConfig(kokoro=k, num_threads=2)))


def asr(d):
	import sherpa_onnx as so
	return so.OfflineRecognizer.from_paraformer(paraformer=f"{d}/model.int8.onnx", tokens=f"{d}/tokens.txt", num_threads=2)


def hear(r, p, sr):
	s = r.create_stream()
	s.accept_waveform(sr, np.concatenate([np.zeros(sr // 4, "f4"), p.astype("f4"), np.zeros(sr // 4, "f4")]))
	r.decode_stream(s)
	return s.result.text


def plain(t):
	return "".join(c for c in t if "\u4e00" <= c <= "\u9fff").replace("到", "倒")      # 同音字不算错


def trim(p, sr):
	"""去掉头尾的静音"""
	w = sr // 100
	e = np.sqrt(np.convolve(p ** 2, np.ones(w) / w, "same"))
	on = np.nonzero(e > e.max() * .045)[0]
	return p[max(0, on[0] - sr // 20):min(len(p), on[-1] + sr // 20)]


def shape(p, sr, pitch, drive):
	"""变调（连同语速），提中高频、压动态、轻微失真：离得远也听得清，像在喊"""
	n = int(len(p) / pitch)
	p = np.interp(np.arange(n) * pitch, np.arange(len(p)), p)
	f = np.fft.rfftfreq(n, 1 / sr)
	db = np.interp(f, [0, 90, 160, 400, 1200, 2600, 4200, 7000, 12000], [-40, -18, -3, 0, 2.5 + drive * 2, 3 + drive * 3, 2 + drive * 2, 0, -4])
	p = np.fft.irfft(np.fft.rfft(p) * 10 ** (db / 20), n)
	w = int(sr * .02)
	e = np.sqrt(np.convolve(p ** 2, np.hanning(w) / np.hanning(w).sum(), "same")) + 1e-5
	ref = np.percentile(e, 80)
	p = p * np.minimum((ref / e) ** .45, 3.0) / ref * .22            # 小声的地方抬起来
	p = np.tanh(p * (1 + drive)) / np.tanh(1 + drive)
	p[:60] *= np.linspace(0, 1, 60)
	k = int(sr * .03)
	p[-k:] *= np.linspace(1, 0, k) ** 2
	loud = np.sqrt(np.mean(np.sort(np.abs(p))[len(p) // 2:] ** 2))   # 有声部分的响度统一
	return np.clip(p * .26 / loud, -.93, .93)


def main():
	t = tts(sys.argv[1])
	os.dup2(os.open(os.devnull, os.O_WRONLY), 2)      # 识别库每句都往外打日志
	r = asr(sys.argv[2]) if len(sys.argv) > 2 else None
	only = sys.argv[3] if len(sys.argv) > 3 else ""             # 第三个参数：只重做名字以它开头的台词
	total = bad = 0
	for key, (who, texts) in LINES.items():
		if not key.startswith(only):
			continue
		for w in who:
			sid, speed, pitch, drive = WHO[w]
			for i, text in enumerate(texts):
				best = None
				for s in ([1, .9, 1.1, .8] if r else [1]):
					a = t.generate(text, sid=sid, speed=speed * s)
					p = shape(trim(np.array(a.samples), a.sample_rate), a.sample_rate, pitch, drive)
					got = hear(r, p, a.sample_rate) if r else ""
					like = difflib.SequenceMatcher(None, plain(got), plain(text)).ratio() if r else 1
					if best is None or like > best[0]:
						best = (like, p, a.sample_rate, got)
					if like > .99:
						break
				like, p, sr, got = best
				f = os.path.normpath(f"{OUT}/vo_{w}_{key}{i + 1}.ogg")
				subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(sr), "-ac", "1", "-i", "-", "-ar", "22050", "-c:a", "libvorbis",
					"-q:a", "2", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact", f], input=(p * 32767).astype("<i2").tobytes(), check=True)
				total += os.path.getsize(f)
				bad += like < .99
				print(f"{os.path.basename(f):24} {len(p) / sr:.2f} 秒  {text}  听写 {got or '-'}", flush=True)
	print(f"共 {total / 1024:.0f} KB，听写不一致 {bad} 句")


if __name__ == "__main__":
	main()
