import { describe, expect, it } from "vitest";
import { cn } from "@/lib/utils";

describe("cn", () => {
  it("joins classes and drops falsy values", () => {
    expect(cn("px-2", false && "hidden", undefined, "py-1")).toBe("px-2 py-1");
  });

  it("lets the later Tailwind class win on conflict", () => {
    expect(cn("px-2", "px-4")).toBe("px-4");
  });
});
