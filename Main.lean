import Mtg

def main : IO UInt32 := do
  let input ← (← IO.getStdin).readToEnd
  match Mtg.handleRequest input with
  | .ok response =>
    IO.println response.compress
    return 0
  | .error requestError =>
    IO.println requestError.encodeJson.compress
    return 1
