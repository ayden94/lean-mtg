import Mtg

def main : IO UInt32 := do
  let input ← (← IO.getStdin).readToEnd
  match Mtg.handleProtocolRequest input with
  | .ok response =>
    IO.println response.compress
    return 0
  | .error response =>
    IO.println response.compress
    return 1
