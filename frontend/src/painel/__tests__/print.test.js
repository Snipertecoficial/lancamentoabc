let mockResult;
const mockCreate = jest.fn();
const mockFrom = jest.fn();
jest.mock("../supabase", () => ({
  supabase: { storage: { from: (b) => { mockFrom(b); return { createSignedUrl: (...a) => { mockCreate(...a); return mockResult(); } }; } } },
}));

const { abrirPrint } = require("../lib/print");

beforeEach(() => { mockCreate.mockClear(); mockFrom.mockClear(); });

test("success: signed URL of 60 s from the atend-comprovacoes bucket", async () => {
  mockResult = async () => ({ data: { signedUrl: "https://x/sig" }, error: null });
  expect(await abrirPrint("a/b.png")).toEqual({ url: "https://x/sig" });
  expect(mockFrom).toHaveBeenCalledWith("atend-comprovacoes");
  expect(mockCreate).toHaveBeenCalledWith("a/b.png", 60);
});

test("null path is indisponivel without calling storage", async () => {
  expect(await abrirPrint(null)).toEqual({ erro: "indisponivel" });
  expect(mockCreate).not.toHaveBeenCalled();
});

test.each([
  [{ statusCode: "404", message: "x" }],
  [{ statusCode: 400, message: "x" }],
  [{ message: "Object not found" }],
])("missing object %j is indisponivel", async (error) => {
  mockResult = async () => ({ data: null, error });
  expect(await abrirPrint("a/b.png")).toEqual({ erro: "indisponivel" });
});

test("other errors and thrown exceptions are falha", async () => {
  mockResult = async () => ({ data: null, error: { statusCode: "500", message: "boom" } });
  expect(await abrirPrint("a/b.png")).toEqual({ erro: "falha" });
  mockResult = async () => { throw new Error("network"); };
  expect(await abrirPrint("a/b.png")).toEqual({ erro: "falha" });
});
