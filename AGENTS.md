# Project
iOS SwiftUI + Metal prototype for a frozen-screen reveal effect.

# Rules
- Use SwiftUI for the host screen.
- Wrap MTKView via UIViewRepresentable.
- Keep rendering logic in Renderer.swift.
- Keep shaders in a single Shaders.metal file.
- Do not use third-party libraries.
- Do not over-abstract.
- First milestone is only MVP architecture, not final visual quality.
- The base UI should be a plain white screen with default text in the center.
- The Metal layer should be transparent and reveal the UI under it where the user touches.
- Keep code easy to tweak for future stages.
