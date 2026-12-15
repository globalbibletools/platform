import { Fragment, memo, useEffect, useMemo, useRef, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { parseVerseId } from "@/verse-utils";
import bookKeys from "@/data/book-keys.json";
import { FetchClient } from "@gracious.tech/fetch-client";
import { fontMap } from "@/fonts";
import { getChapterWords } from "../serverFns/getChapterWords";
import LoadingSpinner from "@/components/LoadingSpinner";
import {
  ButtonSelectorInput,
  ButtonSelectorOption,
} from "@/components/ButtonSelectorInput";
import { useTranslations } from "use-intl";
import DOMPurify from "dompurify";

export interface ChapterContextPanelProps {
  verseId: string;
  language: {
    code: string;
    font: string;
    textDirection: string;
    translationIds: string[];
  };
}

const bibleClient = new FetchClient();

export default function ChapterContextPanel({
  verseId,
  language,
}: ChapterContextPanelProps) {
  const t = useTranslations("TranslationSidebar");
  const { bookId, chapterNumber, verseNumber } = parseVerseId(verseId);
  const chapterId = verseId.slice(0, 5);
  const isHebrew = bookId < 40;

  const hasTranslation = language.translationIds.length > 0;

  const [view, setView] = useState<"original" | "translation">("original");

  const { data: verses, isLoading: isLoadingWords } = useQuery({
    queryKey: ["chapter-words", chapterId, language.code],
    queryFn: ({ queryKey: [, chapterId, languageCode] }) =>
      getChapterWords({
        data: {
          chapterId: chapterId as string,
          languageCode: languageCode as string,
        },
      }),
  });

  const { data: translationData, isLoading: isLoadingTranslation } =
    useChapterTranslationQuery(
      bookId,
      chapterNumber,
      language.translationIds,
      hasTranslation,
    );

  if (isLoadingWords) {
    return (
      <div className="flex items-center justify-center py-8">
        <LoadingSpinner />
      </div>
    );
  }

  if (!verses) {
    return null;
  }

  if (!hasTranslation) {
    return (
      <OriginalText verses={verses} isHebrew={isHebrew} verseId={verseId} />
    );
  }

  return (
    <div className="flex flex-col gap-2 h-full">
      <div className="flex justify-center">
        <ButtonSelectorInput
          name="chapter-view"
          value={view}
          onChange={(value) => setView(value as "original" | "translation")}
        >
          <ButtonSelectorOption value="original">
            {t("chapter_panel.original")}
          </ButtonSelectorOption>
          <ButtonSelectorOption value="translation">
            {t("chapter_panel.translation")}
          </ButtonSelectorOption>
        </ButtonSelectorInput>
      </div>
      <div className="flex-1 min-h-0 overflow-y-auto">
        {view === "original" ?
          <OriginalText verses={verses} isHebrew={isHebrew} verseId={verseId} />
        : <TranslationText
            data={translationData}
            isLoading={isLoadingTranslation}
            language={language}
            chapterNumber={chapterNumber}
            verseNumber={verseNumber}
          />
        }
      </div>
    </div>
  );
}

function OriginalText({
  verses,
  isHebrew,
  verseId,
}: {
  verses: Array<{ id: string; number: number; words: Array<{ text: string }> }>;
  isHebrew: boolean;
  verseId: string;
}) {
  const currentVerseRef = useRef<HTMLSpanElement | null>(null);

  useEffect(() => {
    currentVerseRef.current?.scrollIntoView({
      block: "nearest",
      behavior: "smooth",
    });
  }, [verseId]);

  return (
    <div
      className="text-sm font-mixed leading-relaxed"
      dir={isHebrew ? "rtl" : "ltr"}
    >
      {verses.map((verse) => (
        <span
          key={verse.id}
          ref={verse.id === verseId ? currentVerseRef : null}
          className={
            verse.id === verseId ? "bg-green-200 dark:bg-gray-700 rounded" : ""
          }
        >
          <span className="font-sans font-bold text-xs text-blue-800 dark:text-green-400">
            {verse.number}
          </span>
          &nbsp;
          {verse.words.map((word, i) => (
            <Fragment key={i}>
              {word.text}
              {!word.text.endsWith("\u05BE") &&
                i < verse.words.length - 1 &&
                " "}
            </Fragment>
          ))}{" "}
        </span>
      ))}
    </div>
  );
}

interface ChapterTranslationData {
  name: string;
  shortName: string;
  chapter: string;
  direction: string;
}

function TranslationText({
  data,
  isLoading,
  language,
  chapterNumber,
  verseNumber,
}: {
  data: ChapterTranslationData | undefined;
  isLoading: boolean;
  language: {
    font: string;
    textDirection: string;
  };
  chapterNumber: number;
  verseNumber: number;
}) {
  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-8">
        <LoadingSpinner />
      </div>
    );
  }

  if (!data) {
    return null;
  }

  return (
    <div dir={data.direction} style={{ fontFamily: fontMap[language.font] }}>
      <ChapterHtml
        html={data.chapter}
        chapterNumber={chapterNumber}
        verseNumber={verseNumber}
      />
    </div>
  );
}

const ChapterHtml = memo(function ChapterHtml({
  html,
  chapterNumber,
  verseNumber,
}: {
  html: string;
  chapterNumber: number;
  verseNumber: number;
}) {
  // Sanitize and wrap verse content in a single useMemo. The library's raw
  // HTML only has <sup data-v> verse markers — we wrap the content nodes
  // following each marker in <span data-v> so they can be targeted for
  // highlighting. Doing this on a detached DOM fragment (rather than via
  // useEffect on the live DOM) means React's innerHTML reconciliation can
  // never discard the wrappers.
  const wrappedHtml = useMemo(() => {
    const sanitized = DOMPurify.sanitize(html);
    const temp = document.createElement("div");
    temp.innerHTML = sanitized;

    let currentVerseId = "";
    let wrapper: HTMLSpanElement | null = null;
    temp.querySelectorAll("p").forEach((p) => {
      wrapper = null;
      Array.from(p.childNodes).forEach((child) => {
        if (
          child.nodeType === Node.ELEMENT_NODE &&
          (child as Element).tagName === "SUP" &&
          (child as Element).hasAttribute("data-v")
        ) {
          currentVerseId = (child as Element).getAttribute("data-v") ?? "";
          wrapper = null;
          return;
        }
        if (currentVerseId) {
          if (!wrapper) {
            wrapper = document.createElement("span");
            wrapper.setAttribute("data-v", currentVerseId);
            p.insertBefore(wrapper, child);
          }
          wrapper.appendChild(child);
        }
      });
    });

    return temp.innerHTML;
  }, [html]);

  const containerRef = useRef<HTMLDivElement | null>(null);

  // Highlight and scroll to the current verse whenever it or the HTML changes.
  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;

    container
      .querySelectorAll("span.fb-current-verse")
      .forEach((el) => el.classList.remove("fb-current-verse"));
    const verseKey = `${chapterNumber}:${verseNumber}`;
    const verseSpans = container.querySelectorAll(`span[data-v="${verseKey}"]`);
    verseSpans.forEach((el) => el.classList.add("fb-current-verse"));
    verseSpans[0]?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  }, [wrappedHtml, chapterNumber, verseNumber]);

  return (
    <div
      ref={containerRef}
      className="fetch-bible"
      dangerouslySetInnerHTML={{ __html: wrappedHtml }}
    />
  );
});

function useChapterTranslationQuery(
  bookId: number,
  chapterNumber: number,
  translationIds: string[],
  enabled: boolean,
) {
  return useQuery({
    queryKey: ["chapter-translation", bookId, chapterNumber, translationIds],
    queryFn: async (): Promise<ChapterTranslationData | undefined> => {
      const bookKey = bookKeys[bookId - 1].toLowerCase();
      const collection = await bibleClient.fetch_collection();
      const translations = collection.bibles.get_resources();
      for (const translationId of translationIds) {
        try {
          const book = await collection.bibles.fetch_book(
            translationId,
            bookKey,
            "html",
          );
          const chapterText = book.get_chapter(chapterNumber, {
            attribute: false,
          });
          const translation = translations.find((t) => t.id === translationId);
          if (translation) {
            const { name_local, name_english, name_abbrev, direction } =
              translation;
            return {
              name: name_local ? name_local : name_english,
              shortName: name_abbrev,
              chapter: chapterText,
              direction,
            };
          }
        } catch (e) {
          console.log(e);
          continue;
        }
      }
      return;
    },
    enabled,
  });
}
