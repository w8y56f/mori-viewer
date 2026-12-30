@main
struct NavigationTests {
  static func main() {
    for d in [-1, 1] {
      let edge = d == 1 ? 2 : 0
      func step(_ prompted: Bool = false, visible: Bool = false, repeatKey: Bool = false,
                loop: Bool = true, count: Int = 3) -> Navigation {
        Navigation.step(index: min(count - 1, edge), count: count, direction: d,
                        looping: loop, prompted: prompted, visible: visible, repeating: repeatKey)
      }
      precondition(step() == .prompt)
      precondition(step(true, visible: true) == .stay)
      precondition(step(true, repeatKey: true) == .stay)
      precondition(step(true) == .move(2 - edge))
      precondition(step(loop: false) == .stay)
      precondition(step(count: 1) == .stay)
      precondition(Navigation.step(index: edge, count: 3, direction: -d, looping: true,
                                   prompted: false, visible: true, repeating: false) == .move(1))
    }
    print("Navigation PASS")
  }
}
