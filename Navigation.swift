enum Navigation: Equatable {
  case stay, prompt, move(Int)

  static func step(index: Int, count: Int, direction: Int, looping: Bool,
                   prompted: Bool, visible: Bool, repeating: Bool) -> Navigation {
    guard count > 1 else { return .stay }
    let next = index + direction
    if (0..<count).contains(next) { return .move(next) }
    guard looping, !visible else { return .stay }
    guard prompted else { return .prompt }
    return repeating ? .stay : .move(direction > 0 ? 0 : count - 1)
  }
}
