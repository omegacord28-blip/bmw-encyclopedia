"""Digital-twin import system for the Philadelphia game (stage 23).

    python3 tools/twin.py plan      # test area, tiles, files and links for every source
    python3 tools/twin.py check     # which source hosts this machine can reach
    python3 tools/twin.py build     # builds data/twin/<area>/ from whatever is available

Every layer is optional: a missing source is reported, never invented. Whatever the game shows that
does not come from a real data source is marked as an approximate reconstruction (see provenance.py).
"""
