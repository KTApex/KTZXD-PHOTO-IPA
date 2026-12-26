import SwiftUI

struct BookChapter: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let body: String
}

struct SampleBook: Identifiable, Hashable {
    let id: String
    let title: String
    let author: String
    let category: String
    let progress: Double
    let coverColors: [Color]
    let symbol: String
    let chapters: [BookChapter]
}

enum SampleBooksLibrary {
    static let all: [SampleBook] = [
        SampleBook(
            id: "meditations",
            title: "Meditations",
            author: "Marcus Aurelius",
            category: "Philosophy",
            progress: 0.42,
            coverColors: [Color(red: 0.16, green: 0.22, blue: 0.34), Color(red: 0.08, green: 0.11, blue: 0.19)],
            symbol: "building.columns.fill",
            chapters: [
                BookChapter(
                    title: "Book I — Debts and Lessons",
                    body: """
                    From my grandfather Verus I learned good morals and the government of my temper.

                    From the reputation and remembrance of my father, modesty and a manly character.

                    From my mother, piety and beneficence, and abstinence, not only from evil deeds, but even from evil thoughts; and further, simplicity in my way of living, far removed from the habits of the rich.

                    From my tutor, to endure labor, and to want little, and to work with my own hands, and not to meddle with other people's affairs, and not to be ready to listen to slander.
                    """
                ),
                BookChapter(
                    title: "Book II — On the Morning",
                    body: """
                    Begin the morning by saying to thyself, I shall meet with the busybody, the ungrateful, arrogant, deceitful, envious, unsocial. All these things happen to them by reason of their ignorance of what is good and evil.

                    You have power over your mind—not outside events. Realize this, and you will find strength.

                    Dwell on the beauty of life. Watch the stars, and see yourself running with them.
                    """
                )
            ]
        ),
        SampleBook(
            id: "art-of-war",
            title: "The Art of War",
            author: "Sun Tzu",
            category: "Strategy",
            progress: 0.68,
            coverColors: [Color(red: 0.56, green: 0.14, blue: 0.14), Color(red: 0.26, green: 0.06, blue: 0.08)],
            symbol: "shield.lefthalf.filled",
            chapters: [
                BookChapter(
                    title: "Chapter I — Laying Plans",
                    body: """
                    Sun Tzu said: The art of war is of vital importance to the State. It is a matter of life and death, a road either to safety or to ruin. Hence it is a subject of inquiry which can on no account be neglected.

                    The art of war, then, is governed by five constant factors, to be taken into account in one's deliberations, when seeking to determine the conditions obtaining in the field.

                    These are: The Moral Law; Heaven; Earth; The Commander; Method and discipline.
                    """
                ),
                BookChapter(
                    title: "Chapter III — Attack by Stratagem",
                    body: """
                    Supreme excellence consists in breaking the enemy's resistance without fighting.

                    If you know the enemy and know yourself, you need not fear the result of a hundred battles. If you know yourself but not the enemy, for every victory gained you will also suffer a defeat.
                    """
                )
            ]
        ),
        SampleBook(
            id: "sherlock",
            title: "The Adventures of Sherlock Holmes",
            author: "Arthur Conan Doyle",
            category: "Mystery",
            progress: 0.19,
            coverColors: [Color(red: 0.15, green: 0.36, blue: 0.28), Color(red: 0.07, green: 0.18, blue: 0.15)],
            symbol: "magnifyingglass.circle.fill",
            chapters: [
                BookChapter(
                    title: "I. A Scandal in Bohemia",
                    body: """
                    To Sherlock Holmes she is always the woman. I have seldom heard him mention her under any other name. In his eyes she eclipses and predominates the whole of her sex.

                    It was not that he felt any emotion akin to love for Irene Adler. All emotions, and that one particularly, were abhorrent to his cold, precise but admirably balanced mind.

                    One night—it was on the twentieth of March, 1888—I was returning from a journey to a patient, when my way led me through Baker Street.
                    """
                ),
                BookChapter(
                    title: "II. The Red-Headed League",
                    body: """
                    I had called upon my friend, Mr. Sherlock Holmes, one day in the autumn of last year and found him in deep conversation with a very stout, florid-faced, elderly gentleman with fiery red hair.

                    "You could not possibly have come at a better time, my dear Watson," he said cordially.
                    """
                )
            ]
        ),
        SampleBook(
            id: "pride",
            title: "Pride and Prejudice",
            author: "Jane Austen",
            category: "Classics",
            progress: 0.85,
            coverColors: [Color(red: 0.44, green: 0.30, blue: 0.48), Color(red: 0.22, green: 0.13, blue: 0.26)],
            symbol: "book.closed.fill",
            chapters: [
                BookChapter(
                    title: "Chapter 1",
                    body: """
                    It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife.

                    However little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families, that he is considered the rightful property of some one or other of their daughters.

                    "My dear Mr. Bennet," said his lady to him one day, "have you heard that Netherfield Park is let at last?"
                    """
                ),
                BookChapter(
                    title: "Chapter 2",
                    body: """
                    Mr. Bennet was among the earliest of those who waited on Mr. Bingley. He had always intended to visit him, though to the last always assuring his wife that he should not go; and till the evening after the visit was paid she had no knowledge of it.
                    """
                )
            ]
        )
    ]
}
