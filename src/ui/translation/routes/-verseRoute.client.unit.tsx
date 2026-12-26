import { afterEach, expect, test, vi } from "vitest";
import { act, cleanup, render, screen } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  createMemoryHistory,
  createRootRouteWithContext,
  createRoute,
  createRouter,
  Outlet,
  RouterProvider,
} from "@tanstack/react-router";
import { IntlProvider } from "use-intl";
import { getTranslationVerseData } from "../serverFns/getTranslationVerseData";
import { Route as VerseRoute } from "./$code.$verseId";

vi.mock("../serverFns/getTranslationVerseData", () => ({
  getTranslationVerseData: vi.fn(),
}));
vi.mock("@/shared/i18n/messages", () => ({
  getTranslator: async () => (key: string) => key,
}));
vi.mock("@/shared/navigationCookies", () => ({
  updateTranslateNavigationCookie: vi.fn(),
}));
vi.mock("@/modules/translation/actions/sanityCheck", () => ({
  sanityCheck: vi.fn(),
}));
vi.mock("@/modules/translation/actions/approveAll", () => ({
  approveAll: vi.fn(),
}));
vi.mock("@/modules/translation/actions/linkWords", () => ({
  linkWords: vi.fn(),
}));
vi.mock("@/modules/translation/actions/unlinkPhrase", () => ({
  unlinkPhrase: vi.fn(),
}));
vi.mock("../components/TranslationToolbar", () => ({ default: () => null }));
vi.mock("../components/TranslationReference", () => ({ default: () => null }));
vi.mock("../components/TranslationSidebar", () => ({ default: () => null }));
vi.mock("@/modules/translation/actions/updateGloss", () => ({
  updateGlossAction: vi.fn(),
}));

afterEach(cleanup);

function verseData(verseId: string, firstPhraseId: number) {
  const wordIds = [`${verseId}01`, `${verseId}02`, `${verseId}03`];
  return {
    language: {
      code: "spa",
      font: "Noto Sans",
      textDirection: "ltr",
      isMember: true,
    },
    words: wordIds.map((id) => ({
      id,
      text: id,
      referenceGloss: null,
      suggestions: [],
      modelGlosses: {},
    })),
    phrases: wordIds.map((id, i) => ({ id: firstPhraseId + i, wordIds: [id] })),
  };
}

async function renderVerse(verseId: string) {
  vi.mocked(getTranslationVerseData).mockImplementation((async ({
    data,
  }: {
    data: { verseId: string };
  }) => verseData(data.verseId, parseInt(data.verseId.slice(5)) * 100)) as any);

  const rootRoute = createRootRouteWithContext<{
    queryClient: QueryClient;
    auth: { systemRoles: string[] };
  }>()({ component: Outlet });
  const languageRoute = createRoute({
    getParentRoute: () => rootRoute,
    path: "/translate/$code",
    loader: () => ({ languages: [], currentLanguage: { isMember: true } }),
    component: Outlet,
  });
  const verseRoute = VerseRoute.update({
    id: "/$verseId",
    path: "/$verseId",
    getParentRoute: () => languageRoute,
  } as any);

  const queryClient = new QueryClient();
  const router = createRouter({
    routeTree: rootRoute.addChildren([languageRoute.addChildren([verseRoute])]),
    context: { queryClient, auth: { systemRoles: [] } },
    history: createMemoryHistory({
      initialEntries: [`/translate/spa/${verseId}`],
    }),
  });

  render(
    <IntlProvider locale="en" onError={() => {}}>
      <QueryClientProvider client={queryClient}>
        <RouterProvider router={router as any} />
      </QueryClientProvider>
    </IntlProvider>,
  );
  await screen.findByRole("textbox", { name: new RegExp(`^${verseId}01`) });
  return router;
}

function pressShortcut(key: string) {
  act(() => {
    window.dispatchEvent(new KeyboardEvent("keydown", { key, ctrlKey: true }));
  });
}

function glossInput(wordId: string) {
  return screen.getByRole("textbox", { name: new RegExp(`^${wordId}`) });
}

test("focuses the first and last word of the verse", async () => {
  await renderVerse("01001001");

  pressShortcut("End");
  expect(document.activeElement).toBe(glossInput("0100100103"));

  pressShortcut("Home");
  expect(document.activeElement).toBe(glossInput("0100100101"));
});

test("focuses the first and last word of the current verse after changing verses", async () => {
  const router = await renderVerse("01001001");

  await act(() => router.navigate({ to: "/translate/spa/01001002" } as any));
  await screen.findByRole("textbox", { name: /^0100100201/ });

  pressShortcut("End");
  expect(document.activeElement).toBe(glossInput("0100100203"));

  pressShortcut("Home");
  expect(document.activeElement).toBe(glossInput("0100100201"));
});
