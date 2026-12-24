import { expect, test } from "vitest";
import sample from "../../contracts/instance.json";
import { classify } from "../src/features/account/discovery";
test("requires explicit compatible instance state", () => {
  expect(classify(sample)).toBe("empty");
  expect(classify({ ...sample, initialized: true, instance_key: "abc" })).toBe(
    "ready",
  );
  expect(classify({ ...sample, api_majors: [2] })).toBe("incompatible");
  for (const input of [
    null,
    {},
    "html",
    { ...sample, initialized: "false" },
    { ...sample, initialized: true },
  ])
    expect(classify(input)).toBe("failed");
});
