# audio_react_callbacks.py  - Script CHOP callbacks for /project1/show/audio_react
#
# Turns the two TDAbleton level meters into three show signals:
#   level   0..1  banjo loudness (auto-gained, fast attack, smooth release)
#   hit     0..1  jumps up on each pick attack, then decays (~0.2 s)
#   space   0..1  how much reverb tail is ringing, relative to the banjo
#
# Inputs come from the Show COMP pars:
#   Audiochop  TDA_Level on the banjo track (1-Audio)
#   Spacechop  TDA_Level on the reverb return (Return A)
# Debug channels raw_banjo / raw_space / peak are the unprocessed meter values.

import math

FLOOR = 0.01          # banjo meter below this = silence / noise
PEAK_FORGET = 0.08    # 1/s: how fast the auto-gain forgets a loud peak (~12 s)
MIN_PEAK = 0.05       # never auto-gain quieter than this
HIT_RATIO = 1.5       # attack = instant level this many times above the recent average
HIT_MIN = 0.2         # ...and at least this fraction of the recent peak
HIT_COOLDOWN = 0.06   # s between hits
HIT_DECAY = 6.0       # 1/s
SPACE_REF = 0.5       # reverb level equal to this fraction of the banjo peak = space 1

_s = {'t': None, 'fast': 0.0, 'slow': 0.0, 'peak': MIN_PEAK, 'level': 0.0,
      'hit': 0.0, 'cool': 0.0, 'space': 0.0}


def _amp(chop):
    if chop is None or chop.numChans == 0:
        return 0.0
    vals = [abs(c[0]) for c in chop.chans() if c.name.startswith('level/')]
    return max(vals) if vals else 0.0


def _ease(cur, target, rate, dt):
    return cur + (target - cur) * (1.0 - math.exp(-rate * dt))


def onSetupParameters(scriptOp):
    return


def onPulse(par):
    return


def onCook(scriptOp):
    scriptOp.clear()
    scriptOp.numSamples = 1
    show = parent.Show
    now = absTime.seconds
    dt = 1.0 / 60.0 if _s['t'] is None else min(0.25, max(1e-4, now - _s['t']))
    _s['t'] = now

    on = bool(show.par.Audioreact)
    a = _amp(show.par.Audiochop.eval()) * float(show.par.Audiogain)
    r = _amp(show.par.Spacechop.eval()) * float(show.par.Audiogain)

    # envelopes
    _s['fast'] = a if a > _s['fast'] else _ease(_s['fast'], a, 12.0, dt)
    _s['slow'] = _ease(_s['slow'], a, 3.0, dt)
    _s['peak'] = max(MIN_PEAK, a, _s['peak'] * math.exp(-PEAK_FORGET * dt))
    peak = _s['peak']

    # level
    target = min(1.0, max(0.0, (_s['fast'] - FLOOR) / max(peak - FLOOR, 1e-4)))
    rate = 30.0 if target > _s['level'] else 4.0
    _s['level'] = _ease(_s['level'], target, rate, dt)

    # hits (pick attacks)
    _s['cool'] = max(0.0, _s['cool'] - dt)
    _s['hit'] *= math.exp(-HIT_DECAY * dt)
    if (_s['cool'] <= 0.0 and a > 2 * FLOOR and a > HIT_MIN * peak
            and a > HIT_RATIO * max(_s['slow'], FLOOR)):
        strength = min(1.0, 0.4 + 0.6 * a / peak)
        _s['hit'] = max(_s['hit'], strength)
        _s['cool'] = HIT_COOLDOWN

    # space (reverb tail relative to the banjo's recent peak)
    sp = min(1.0, r / max(SPACE_REF * peak, 1e-4))
    _s['space'] = _ease(_s['space'], sp, 3.0, dt)

    k = 1.0 if on else 0.0
    for name, val in (('level', _s['level'] * k), ('hit', _s['hit'] * k), ('space', _s['space'] * k),
                      ('raw_banjo', a), ('raw_space', r), ('peak', peak)):
        scriptOp.appendChan(name)[0] = float(val)
    return
