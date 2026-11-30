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
	if st['mode'] == 'play':
		return min(st['bar0'] + (now - st['t0']) * _bps(), END_BAR - 0.001)
	if st['mode'] == 'loop':
		_, _, s, e = SECTIONS[st['sec']]
		return s + ((now - st['t0']) * _bps()) % (e - s)
	return st['bar0']


def Status():
	st = _state()
	b = Bar()
	return '%s | bar %d of 96 | %s' % (st['mode'], int(b) + 1, SECTIONS[SectionAt(b)][1])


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


def _step(d):
	st = _state()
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


def OpenPreview():
	"""Floating window on the flat head texture (any scene). Turns Preview on so it shows
	with no banjo tracked; turn Preview off again before the show."""
	_show().par.Preview = True
	op('glsl_head').openViewer(unique=True, borders=True)
