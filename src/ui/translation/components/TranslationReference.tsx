import { fontMap } from "@/fonts";
import { parseVerseId } from "@/verse-utils";
import bookKeys from "@/data/book-keys.json";
import { FetchClient } from "@gracious.tech/fetch-client";
import { useQuery } from "@tanstack/react-query";

export interface TranslationReferenceProps {
  className?: string;
  verseId: string;
  language: { textDirection: string; font: string; translationIds: string[] };
}

const client = new FetchClient();

export default function TranslationReference({
  className = "",
  verseId,
  language,
}: TranslationReferenceProps) {
  const { data } = useTranslationQuery(verseId, language.translationIds);

  if (!data) {
    return;
  }

  return (
    <p
      className={`text-base ${className}`}
      dir={data.direction}
      style={{
        fontFamily: fontMap[language.font],
      }}
    >
      <span className="text-sm font-bold me-2" title={data.name}>
        {data.shortName}
      </span>
      <span>{data.translation}</span>
    </p>
  );
}

function useTranslationQuery(verseId: string, translationIds: string[]) {
  return useQuery({
    queryKey: ["verse-translation", verseId, translationIds],
    queryFn: async () => {
      const { bookId, chapterNumber, verseNumber } = parseVerseId(verseId);
      const bookKey = bookKeys[bookId - 1].toLowerCase();
      const collection = await client.fetch_collection();
      const translations = collection.bibles.get_resources();
      for (const translationId of translationIds) {
        try {
          const book = await collection.bibles.fetch_book(
            translationId,
            bookKey,
            "txt",
          );
          const verseTranslation = book.get_verse(chapterNumber, verseNumber, {
            attribute: false,
            verse_nums: false,
            headings: false,
            notes: false,
          });
          const translation = translations.find((t) => t.id === translationId);
          if (translation) {
            const { name_local, name_english, name_abbrev, direction } =
              translation;
            return {
              name: name_local ? name_local : name_english,
              shortName: name_abbrev,
              translation: verseTranslation,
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
  });
}
