"""Import on a trusted host with this directory on sys.path, never as a model tool."""
from hashlib import sha256
from client import observe, connect


def completed(observation, rank, turn, call, tool, output: bytes, independent_check):
    """The check must bind its result to this call, target and observed digest.

    Return None if unknown, otherwise (1 or -1, immutable evidence reference).
    Retries must use the same IDs and proof; never repeat the side effect here.
    """
    digest = sha256(output).hexdigest()
    receipt = observe(observation, rank, turn, call, tool, digest)
    verdict = independent_check(turn, call, tool, digest)
    if verdict is not None:
        direction, proof = verdict
        if type(direction) is not int or direction not in (-1, 1) or not proof.strip():
            raise ValueError('invalid verification')
        with connect() as db:
            db.execute('select zorg5.verify(%s,%s,%s)', (receipt, direction, proof))
    return receipt
