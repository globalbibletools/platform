import { verseCounts, missingVerses } from "@/data/verse-counts.json";
import bookKeys from "@/data/book-keys.json";
import fuzzysort from "fuzzysort";

export interface VerseInfo {
  bookId: number;
  chapterNumber: number;
  verseNumber: number;
}

export type ChapterInfo = {
  bookId: number;
  chapterNumber: number;
};

export function decrementVerseId(verseId: string) {
  let { bookId, chapterNumber, verseNumber }: VerseInfo = parseVerseId(verseId);
  verseNumber -= 1;
  if (verseNumber < 1) {
    chapterNumber -= 1; // Wrap to previous chapter
    if (chapterNumber < 1) {
      bookId -= 1; // Wrap to previous book.
      if (bookId < 1) {
        bookId = 66; // Wrap around to Revelation.
      }
      chapterNumber = chapterCount(bookId);
    }
    verseNumber = verseCount(bookId, chapterNumber);
  }

  const newVerseId = generateVerseId({ bookId, chapterNumber, verseNumber });
  if (missingVerseIds.has(newVerseId)) {
    return decrementVerseId(newVerseId);
  }
  return newVerseId;
}
export function incrementVerseId(verseId: string) {
  let { bookId, chapterNumber, verseNumber }: VerseInfo = parseVerseId(verseId);
  verseNumber += 1;
  if (verseNumber > verseCount(bookId, chapterNumber)) {
    chapterNumber += 1; // Wrap to next chapter.
    if (chapterNumber > chapterCount(bookId)) {
      bookId += 1; // Wrap to next book.
      if (bookId > 66) {
        bookId = 1; // Wrap around to Genesis.
      }
      chapterNumber = 1;
    }
    verseNumber = 1;
  }

  const newVerseId = generateVerseId({ bookId, chapterNumber, verseNumber });
  if (missingVerseIds.has(newVerseId)) {
    return incrementVerseId(newVerseId);
  }
  return newVerseId;
}

export function bookFirstVerseId(bookId: number) {
  const verseId = generateVerseId({ bookId, chapterNumber: 1, verseNumber: 1 });
  if (missingVerseIds.has(verseId)) {
    return incrementVerseId(verseId);
  }

  return verseId;
}
export function bookLastVerseId(bookId: number) {
  const chapterNumber = chapterCount(bookId);
  const verseNumber = verseCount(bookId, chapterNumber);

  const verseId = generateVerseId({ bookId, chapterNumber, verseNumber });
  if (missingVerseIds.has(verseId)) {
    return decrementVerseId(verseId);
  }

  return verseId;
}

const REFERENCE_REGEX = /^(.+?)(?:[.]?\s*(\d+)(?:([:.,]|\s)(\d+))?)?[;.,]?$/;

export function parseReferenceParts(
  reference: string,
): { bookToken?: string; chapterToken?: string } | undefined {
  const trimmedReference = reference.trim();
  const matches = trimmedReference.match(REFERENCE_REGEX);

  if (!matches) {
    return;
  }

  const bookToken = matches?.[1];
  const chapterToken = matches?.[2];

  return { bookToken, chapterToken };
}

export function findBookMatches<T extends { name: string }>(
  input: string,
  books: Array<T>,
): Array<T> {
  return fuzzysort
    .go(input.toLowerCase(), books, {
      key: "name",
      threshold: 0,
      limit: 0,
    })
    .map((result) => result.obj);
}

export function parseReference(
  reference: string,
  bookNameList: string[],
): string | null {
  // Parse the reference into three parts.
  const matches = reference.match(REFERENCE_REGEX);
  if (matches == null) {
    return null;
  }
  const [, bookStr, chapterStr, , verseStr] = matches;

  // Find the book ID.
  let bookId;
  const bookNames = bookNameList.map((name, i) => ({
    name,
    id: i + 1,
  }));
  const results = fuzzysort.go(bookStr.toLowerCase().trim(), bookNames, {
    key: "name",
    threshold: 0,
    limit: 0,
  });
  if (results.length > 0) {
    bookId = results[0].obj.id;
  } else {
    return null;
  }

  // Coerce the chapter number to be valid.
  const chapterNumber =
    chapterStr ? clamp(parseInt(chapterStr), 1, chapterCount(bookId)) : 1;
  // Coerce the verse number to be valid.
  const verseNumber =
    verseStr ?
      clamp(parseInt(verseStr), 1, verseCount(bookId, chapterNumber))
    : 1;
  const verseId = generateVerseId({ bookId, verseNumber, chapterNumber });
  if (missingVerseIds.has(verseId)) {
    return null;
  }
  return verseId;
}

const PERMALINK_REFERENCE_REGEX = /^([^.]+)\.(\d+)$/;

export function parseChapterPermalinkReference(reference: string) {
  const match = reference.match(PERMALINK_REFERENCE_REGEX);
  if (!match) {
    return null;
  }

  const [, bookName, chapter] = match;
  const bookId = 1 + bookKeys.findIndex((name) => name === bookName);
  if (bookId <= 0) {
    return null;
  }

  const chapterNumber = parseInt(chapter);

  if (
    chapterNumber % 1 !== 0 ||
    chapterNumber <= 0 ||
    chapterNumber > chapterCount(bookId)
  ) {
    return null;
  }

  return `${bookId.toString().padStart(2, "0")}${chapterNumber.toString().padStart(3, "0")}`;
}

export function generateChapterPermalinkReference(chapterId: string) {
  const { bookId, chapterNumber } = parseVerseId(chapterId);
  const bookKey = bookKeys[bookId - 1];
  if (!bookKey) {
    throw new Error(`Invalid bookId ${bookId} in chapterId "${chapterId}"`);
  }
  return `${bookKey}.${chapterNumber}`;
}

export function parseVerseId(verseId: string): VerseInfo {
  const bookId = parseInt(verseId.slice(0, 2));
  const chapterNumber = parseInt(verseId.slice(2, 5));
  const verseNumber = parseInt(verseId.slice(5, 8));
  return { bookId, chapterNumber, verseNumber };
}
export function generateVerseId({
  bookId,
  chapterNumber,
  verseNumber,
}: VerseInfo) {
  return [
    bookId.toString().padStart(2, "0"),
    chapterNumber.toString().padStart(3, "0"),
    verseNumber.toString().padStart(3, "0"),
  ].join("");
}
export function generateChapterId({ bookId, chapterNumber }: ChapterInfo) {
  return [
    bookId.toString().padStart(2, "0"),
    chapterNumber.toString().padStart(3, "0"),
  ].join("");
}

export function parseReferenceRange(
  reference: string,
  bookNameList: string[],
): string[] {
  const results = reference.split("-");
  const base = parseReference(results[0], bookNameList);
  if (base == null) {
    return [];
  } else if (results.length === 1) {
    return [base];
  } else {
    const {
      bookId,
      chapterNumber,
      verseNumber: firstVerseNumber,
    } = parseVerseId(base);
    const endVerseNumber = parseInt(results[1]);
    const sequence = [base];
    for (
      let verseNumber = firstVerseNumber + 1;
      verseNumber <= endVerseNumber;
      verseNumber++
    ) {
      sequence.push(generateVerseId({ bookId, chapterNumber, verseNumber }));
    }
    return sequence;
  }
}

export function decrementChapterId(chapterId: string) {
  let { bookId, chapterNumber }: VerseInfo = parseVerseId(chapterId);
  chapterNumber -= 1;
  if (chapterNumber < 1) {
    bookId -= 1; // Wrap to previous book.
    if (bookId < 1) {
      bookId = 66; // Wrap around to Revelations.
    }
    chapterNumber = chapterCount(bookId); // Last chapter of the book.
  }
  return `${bookId.toString().padStart(2, "0")}${chapterNumber
    .toString()
    .padStart(3, "0")}`;
}
export function incrementChapterId(chapterId: string) {
  let { bookId, chapterNumber }: VerseInfo = parseVerseId(chapterId);
  chapterNumber += 1; // Wrap to next chapter.
  if (chapterNumber > chapterCount(bookId)) {
    bookId += 1; // Wrap to next book.
    if (bookId > 66) {
      bookId = 1; // Wrap around to Genesis.
    }
    chapterNumber = 1;
  }
  return `${bookId.toString().padStart(2, "0")}${chapterNumber
    .toString()
    .padStart(3, "0")}`;
}

export function bookFirstChapterId(bookId: number) {
  return generateChapterId({ bookId, chapterNumber: 1 });
}
export function bookLastChapterId(bookId: number) {
  const chapterNumber = chapterCount(bookId);
  return generateChapterId({ bookId, chapterNumber });
}

export function isOldTestament(verseId: string): boolean {
  const matthewBookId = 40;
  return parseVerseId(verseId).bookId < matthewBookId;
}

export function chapterCount(bookId: number): number {
  return verseCounts[bookId - 1].length;
}

export function verseCount(bookId: number, chapterNumber: number): number {
  return verseCounts[bookId - 1][chapterNumber - 1];
}

function clamp(num: number, min: number, max: number) {
  return Math.min(Math.max(num, min), max);
}

const missingVerseIds = new Set(
  missingVerses.map(({ bookId, chapter, verse }) =>
    generateVerseId({ bookId, chapterNumber: chapter, verseNumber: verse }),
  ),
);
