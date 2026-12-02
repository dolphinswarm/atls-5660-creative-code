# song_control.py  - the "12:09 am" show clock (song scene = shader scene 6)
#
# The shader draws every section from one number: the song position in bars
# (Show par Songbar). This module decides that number:
#   play   bars run from a start point at Songbpm (4/4), holding on the last bar
#   loop   one section repeats forever (testing a single scene)
#   stop   the bar is frozen where it was
#
# Song page pars: Section menu (picking one loops it), Play (from the top),
# Play From Section, Loop Section, Stop, Prev / Next Section.
# Keys (TD focused): 7 song scene, P play from top, O play from picked section,
#   L loop picked section, S stop/freeze, J previous section, K next section.
#
# Ableton sync (Song page Sync = Ableton, the default): when Ableton's transport
# starts, the song scene comes up and the bar follows Ableton's song position
# (mode 'follow'); when it stops, the bar freezes. Ableton wins over P / L while it
# plays. Bar offset = how many bars into the Ableton arrangement the song starts
# (e.g. 1 if there's a one-bar count-in). chopexec_ableton calls AbletonPlay/Stop.

SECTIONS = [
	# name      label                                start  end (bars)
	('intro',   'Intro (dial, hands at 12)',          0,  8),
	('v1a',     'V1: purple sky / clock',             8, 12),
	('v1b',     'V1: arrows / stays inside',         12, 16),
	('int1',    'Interlude 1',                       16, 20),
	('v2a',     'V2: six elemental words',           20, 24),
	('v2b',     'V2: margins / lines blurred',       24, 28),
	('int2',    'Interlude 2 (ramp)',                28, 32),
	('chorus1', 'Chorus 1 (hum, held in)',           32, 40),
	('int3',    'Interlude 3 (moon tries to rise)',  40, 48),
	('v3a',     'V3: built a moon',                  48, 52),
	('v3b',     'V3: craters (inverted audio)',      52, 56),
	('dawn',    'Dawn interlude',                    56, 60),
	('v4a',     'V4: curtains',                      60, 64),
	('v4b',     'V4: smudges / rephrase',            64, 68),
	('int5',    'Interlude 5 (ramp)',                68, 72),
	('final',   'Final chorus (shout)',              72, 88),
	('ending',  'Ending (12:09 again)',              88, 96),
]
NAMES = [s[0] for s in SECTIONS]
END_BAR = 96.0
SONG_SCENE = 'song'
KEYS = {'p': 'Play', 'o': 'PlayFrom', 'l': 'Loop', 's': 'Stop', 'j': 'Prev', 'k': 'Next'}


def _show():
	return parent.Show


def _now():
	return float(op('null_time')['t'])


_abl = {'raw': None, 'est': None, 'tl': None}


def _ableton_bar(now):
	"""Ableton song position in bars, as a steady clock. TDAbleton's position updates arrive
	unevenly, so snapping to each one made the picture stutter (and even step backwards).
	Instead a local clock runs at Ableton's tempo on wall-clock time, and each new update
	only nudges it 15% of the way; a jump of more than a beat (a locate) snaps straight there."""
	import time
	a = op('null_ableton')
	raw = float(a['time'])
	bpb = float(a['signature_numerator']) or 4.0
	tempo = float(a['tempo']) or float(_show().par.Songbpm.eval())
	w = time.perf_counter()
	if a['play'] < 0.5 or _abl['est'] is None or _abl['tl'] is None:
		est = raw
	else:
		est = _abl['est'] + (w - _abl['tl']) * tempo / 60.0
		if raw != _abl['raw']:
			err = raw - est
			est = raw if abs(err) > 1.0 else est + 0.15 * err
	_abl['raw'], _abl['est'], _abl['tl'] = raw, est, w
	beats = est
	bar = beats / bpb
	m = _locator_map(bpb)
	if m is None:                                             # no usable locators: plain offset
		return bar - float(_show().par.Songoffset.eval())
	return _warp(bar, m)


# --- Ableton locators are the source of truth for the song's form ---
# The shader's picture is laid out on a fixed 96-bar "design" timeline (SECTIONS).
# Each Ableton locator, in order, marks the start of one of these design anchors, and
# the song's end marks design bar 96. In between, the bar is stretched linearly, so a
# section that's longer in Ableton plays its visuals slower, and a shorter one faster.
# Bars before the first locator (count-in) stay at design bar 0.
#   locator:  Intro  V1  int  V2  int  Ch1  int  V3  int(dawn)  V4  int  Final  Outro  [End]
ANCHORS = [0, 8, 16, 20, 28, 32, 40, 48, 56, 60, 68, 72, 88]
OUTRO_BARS = 8.0


def _locator_map(bpb):
	"""[(ableton_bar, design_bar), ...] from the Ableton locators, or None if they don't
	match ANCHORS. An extra last locator named 'End' marks the end; otherwise the outro is
	OUTRO_BARS long (Ableton's song length grows while the transport runs, so it can't)."""
	song = parent.Project.op('tdAbletonPackage/abletonSong1')
	t = song.op('cuePointTable')
	locs = sorted((float(t[i, 1]) / bpb, t[i, 2].val) for i in range(t.numRows))
	end = None
	if locs and locs[-1][1].strip().lower() == 'end':
		end = locs.pop()[0]
	if len(locs) != len(ANCHORS):
		return None
	if end is None:
		end = locs[-1][0] + OUTRO_BARS
	pts = [(b, d) for (b, _), d in zip(locs, ANCHORS)] + [(max(end, locs[-1][0] + 1.0), END_BAR)]
	return pts


def _warp(bar, pts):
	if bar <= pts[0][0]:
		return 0.0
	for (b0, d0), (b1, d1) in zip(pts, pts[1:]):
		if bar < b1:
			return d0 + (bar - b0) / (b1 - b0) * (d1 - d0)
	return END_BAR


def _synced():
	return _show().par.Songsync.eval() == 'ableton'


def _bps():
	return max(1.0, float(_show().par.Songbpm.eval())) / 240.0     # 4 beats per bar


def _state():
	st = _show().fetch('song_state', None)
	if st is None:
		st = {'mode': 'stop', 't0': 0.0, 'bar0': 0.0, 'sec': 0}
	return st


def _set_state(**kw):
	st = dict(_state())
	st.update(kw)
	_show().store('song_state', st)


def _index(name):
	return NAMES.index(name) if name in NAMES else 0


def SectionAt(bar):
	for i, (_, _, s, e) in enumerate(SECTIONS):
		if bar < e:
			return i
	return len(SECTIONS) - 1


def Bar():
	"""Song position in bars. Called every frame by the Songbar par expression."""
	now = _now()
	st = _state()
	if st['mode'] == 'follow':
		return max(0.0, min(_ableton_bar(now), END_BAR - 0.001))
	if st['mode'] == 'play':
		return min(st['bar0'] + (now - st['t0']) * _bps(), END_BAR - 0.001)
	if st['mode'] == 'loop':
		_, _, s, e = SECTIONS[st['sec']]
		return s + ((now - st['t0']) * _bps()) % (e - s)
	return st['bar0']


def Status():
	st = _state()
	b = Bar()
	label = SECTIONS[SectionAt(b)][1]
	if st['mode'] == 'follow':
		a = op('null_ableton')
		bpb = float(a['signature_numerator']) or 4.0
		how = 'locators' if _locator_map(bpb) else 'NO LOCATOR MATCH (offset only)'
		return 'Ableton bar %d (%s) | %s' % (int(float(a['time']) / bpb) + 1, how, label)
	return '%s | bar %d of 96 | %s' % (st['mode'], int(b) + 1, label)


def _ensure_scene(pick):
	"""Show the song scene and keep Scene Pick in sync: 'song' while the show plays,
	'song_<section>' while a section loops. Fades like any scene pick."""
	show = _show()
	if show.par.Mode.eval() in ('black', 'test'):
		show.par.Mode = 'show'
	if show.par.Scenepick.eval() != pick:
		show.store('scene_pick_internal', pick)   # scene_control.Pick: fade only, don't restart
		show.par.Scenepick = pick
	else:
		op('scene_control').module.FadeTo(SONG_SCENE)


def Play(from_bar=0.0):
	_ensure_scene(SONG_SCENE)
	_set_state(mode='play', t0=_now(), bar0=float(from_bar))


def PlayFrom():
	Play(SECTIONS[_index(_show().par.Songsection.eval())][2])


def Loop(name=None):
	show = _show()
	name = name or show.par.Songsection.eval()
	_ensure_scene('song_' + name)
	_set_state(mode='loop', t0=_now(), sec=_index(name))
	if show.par.Songsection.eval() != name:
		show.par.Songsection = name          # keep the Song page in sync (re-loop is harmless)


def Stop():
	_set_state(mode='stop', bar0=Bar())


def AbletonPlay():
	"""Ableton transport started: show the song scene and follow its position."""
	if not _synced():
		return
	_abl.update(raw=None, est=None, tl=None)    # start fresh from Ableton's position, never a stale clock
	EnsureTimeListener()
	_ensure_scene(SONG_SCENE)
	_set_state(mode='follow')


def AbletonStop():
	if _state()['mode'] == 'follow':
		Stop()


def _step(d):
	st = _state()
	if st['mode'] == 'follow':
		return                                # Ableton owns the position; move it there
	i = st['sec'] if st['mode'] == 'loop' else SectionAt(Bar())
	i = max(0, min(len(SECTIONS) - 1, i + d))
	if st['mode'] == 'play':
		Play(SECTIONS[i][2])                  # jump the running show to that section
	else:
		_show().par.Songsection = NAMES[i]    # parexec_song loops it


def Next():
	_step(1)


def Prev():
	_step(-1)


def Key(key):
	if key in KEYS:
		globals()[KEYS[key]]()
		return True
	return False


def OnPar(par):
	"""parexec_song: menu pick loops that section; pulses map to the functions above."""
	n = par.name
	if n == 'Songsection':
		Loop(par.eval())
	elif n == 'Songplay':
		Play()
	elif n == 'Songplayfrom':
		PlayFrom()
	elif n == 'Songloop':
		Loop()
	elif n == 'Songstop':
		Stop()
	elif n == 'Songnext':
		Next()
	elif n == 'Songprev':
		Prev()
	elif n == 'Openpreview':
		OpenPreview()
	elif n == 'Bigreverb':
		SetBigReverb(par.eval())
	elif n == 'Openscreen':
		op('window_screen').par.winopen.pulse()
	elif n == 'Closescreen':
		op('window_screen').par.winclose.pulse()


def OpenPreview():
	"""Floating window on the flat head texture (any scene). Turns Preview on so it shows
	with no banjo tracked; turn Preview off again before the show."""
	_show().par.Preview = True
	op('glsl_head').openViewer(unique=True, borders=True)


# --- Foot pedal (M-Vave Chocolate Plus, sends Program Change 1-4 on channel 1) ---
# midiin_pedal_callbacks calls Pedal(n). Ableton doesn't map Program Change, so TD
# listens to the pedal and drives Ableton's transport through TDAbleton.
#   1  play / stop          (Ableton transport; internal timer if Sync = timer)
#   2  restart from the top
#   3  color cycle + afterimage on / off
#   4  (unused - the big reverb toggle below is kept but unassigned)
# PedalBlack (Mode black <-> show) is kept below, unassigned, in case a panic button
# is wanted later.

def _abl_song():
	return parent.Project.op('tdAbletonPackage/abletonSong1')


def _abl_playing():
	return op('null_ableton')['play'] > 0.5


def PedalPlay():
	if _synced():
		s = _abl_song()
		(s.par.Stop if _abl_playing() else s.par.Play).pulse()
	elif _state()['mode'] == 'play':
		Stop()
	else:
		Play()


def PedalBlack():
	show = _show()
	show.par.Mode = 'show' if show.par.Mode.eval() == 'black' else 'black'


def PedalRestart():
	if not _synced():
		Play(0.0)
		return
	s = _abl_song()
	s.par.Stop.pulse()                                  # stop, then stop again =
	run("args[0].par.Stop.pulse()", s, delayMilliSeconds=150)   # back to 1.1.1
	run("args[0].par.Play.pulse()", s, delayMilliSeconds=300)


PEDALS = {1: PedalPlay, 2: PedalRestart}


def Pedal(n):
	f = PEDALS.get(n)
	if f:
		f()


# --- Color cycle + afterimage (pedal switch 3, Show page "Color Cycle" toggle) ---
# On: the picture's hue rotates one full turn every CYCLE_BARS bars and the trails get
# heavy. On/off eases over CYCLE_EASE seconds. glsl_head reads uG (x = hue turn,
# y = amount); glsl_out's afterglow expression adds CycleAmt().
CYCLE_BARS = 4.0
CYCLE_EASE = 1.0
CYCLE_GLOW = 0.96


def CycleAmt():
	show = _show()
	on = bool(show.par.Colorcycle.eval())
	now = _now()
	st = show.fetch('cycle_state', None)
	if st is None or st['on'] != on:
		prev = st['amt'] if st else 0.0
		st = {'on': on, 't': now, 'from': prev, 'amt': prev}
	k = min(1.0, (now - st['t']) / CYCLE_EASE)
	k = k * k * (3.0 - 2.0 * k)
	st['amt'] = st['from'] + ((1.0 if on else 0.0) - st['from']) * k
	show.store('cycle_state', st)
	return st['amt']


def CycleHue():
	tempo = float(op('null_ableton')['tempo']) or float(_show().par.Songbpm.eval())
	return (_now() * tempo / 240.0 / CYCLE_BARS) % 1.0


def PedalCycle():
	show = _show()
	show.par.Colorcycle = not show.par.Colorcycle.eval()


PEDALS[3] = PedalCycle


# --- Big reverb on/off (pedal switch 4, Show page "Big Reverb" toggle) ---
# Snaps the sends to Return A (the big reverb) between 0 and each track's "on" level.
# Return B (small reverb) is the always-on layer and isn't touched. Turning the send off
# (not the reverb) lets the tail ring out naturally. Levels are Ableton send values (0..1).
BIG_REVERB_SEND = 0           # Return A
BIG_REVERB_ON = {'🪕Banjo Mic': 1.0, '🎤Vocal Mic': 1.0}   # Ableton track names (exact, emoji included)


def SetBigReverb(on):
	levels = {n: (v if on else 0.0) for n, v in BIG_REVERB_ON.items()}
	code = ("[setattr(t.mixer_device.sends[%d], 'value', %r[t.name]) for t in SONG.tracks "
			"if t.name in %r and len(t.mixer_device.sends) > %d]"
			% (BIG_REVERB_SEND, levels, list(levels), BIG_REVERB_SEND))
	parent.Project.op('tdAbletonPackage/tdAbleton').RunRemoteCode(code)


def PedalReverb():
	show = _show()
	show.par.Bigreverb = not show.par.Bigreverb.eval()     # parexec_song -> SetBigReverb


# PEDALS[4] = PedalReverb   # dropped 12/1: reverb is automated in Ableton; switch 4 is unused


# --- Pedal auto-reconnect ---------------------------------------------------------
# If the pedal sleeps, gets unplugged or the cable is bumped, TD keeps a dead MIDI
# connection and never reconnects. exec_frame calls MidiWatch() every frame; every
# MIDI_WATCH_SECONDS it asks Windows whether the pedal is present, and reopens
# midiin_pedal when it (re)appears or when the MIDI In DAT reports an error.
MIDI_DEVICE = 'FootCtrlPlus'
MIDI_WATCH_SECONDS = 2.0         # wall clock: frame numbers skip when TD drops frames
_midi = {'present': None, 'last': 0.0}


def _midi_present():
	import ctypes

	class _Caps(ctypes.Structure):
		_fields_ = [('wMid', ctypes.c_ushort), ('wPid', ctypes.c_ushort),
					('vDriverVersion', ctypes.c_uint), ('szPname', ctypes.c_wchar * 32),
					('dwSupport', ctypes.c_uint)]
	w = ctypes.windll.winmm
	for i in range(w.midiInGetNumDevs()):
		c = _Caps()
		if w.midiInGetDevCapsW(i, ctypes.byref(c), ctypes.sizeof(c)) == 0 and MIDI_DEVICE in c.szPname:
			return True
	return False


def ReopenPedal():
	d = op('midiin_pedal')
	d.par.active = False
	run("args[0].par.active = True", d, delayFrames=2)


def MidiWatch():
	import time
	now = time.perf_counter()
	if now - _midi['last'] < MIDI_WATCH_SECONDS:
		return
	_midi['last'] = now
	try:
		present = _midi_present()
	except Exception:
		return
	EnsureTimeListener()                           # survives TDAbleton reconnects
	was = _midi['present']
	_midi['present'] = present
	if not present:
		return
	if was is False or 'Could not open' in op('midiin_pedal').warnings():
		ReopenPedal()


# --- Venue screen output -----------------------------------------------------------
# glsl_screen renders the same picture as glsl_head (same shader file) but always upright
# and always visible, so a screen behind the performer shows the big version even when
# tracking drops. fit_screen centers it on black at 1920x1080; window_screen shows it
# full-screen on Screen page > Display. Open/Close Screen Window pulses are handled in OnPar.


# --- Song position feed -------------------------------------------------------------
# TDAbleton normally gets the playhead from the TDA_Master Max device, which stopped
# sending after Ableton crashed (12/1). The Remote Script can report it too: a listener on
# SONG.current_song_time writes /song/info/time, the same channel null_ableton reads.
# Listeners are keyed, so adding it repeatedly is harmless; a TDAbleton reconnect drops
# it, so MidiWatch (every 2 s) and AbletonPlay re-add it.
def EnsureTimeListener():
	try:
		s = parent.Project.op('tdAbletonPackage/abletonSong1')
		s.ext.AbletonSongExt.addListener(('SONG', 'current_song_time', '/song/info/time', s.id))
	except Exception:
		pass
