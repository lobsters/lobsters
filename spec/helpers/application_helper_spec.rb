require "rails_helper"

describe ApplicationHelper do
  describe "errors_for" do
    it "escapes messages" do
      story = Story.new
      story.errors.add(:base, "<script>alert(1)</script>")
      expect(helper.errors_for(story)).to include("<li>&lt;script&gt;alert(1)&lt;/script&gt;</li>")
    end
  end

  describe "excerpt_fragment_around_link" do
    it "strips HTML tags besides the link" do
      comment = create(:comment, comment: "I **love** [example](https://example.com) so much")
      expect(comment.markeddown_comment).to include("strong") # the double star
      excerpt = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.com")
      expect(excerpt).to_not include("strong")
      expect(excerpt).to start_with("I love")    # text before
      expect(excerpt).to include("example.com")  # link href
      expect(excerpt).to end_with("so much")     # text after
    end

    it "strips HTML tags wrapping the link" do
      comment = create(:comment, comment: "I **love [example](https://example.com)**")
      expect(comment.markeddown_comment).to include("strong") # the double star
      excerpt = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.com")
      expect(excerpt).to_not include("strong")
      expect(excerpt).to include("example.com")
    end

    it "excerpts even in multiple nesting" do
      comment = create(:comment, comment: "See:\n\n * an _[example](https://example.com)_")
      expect(comment.markeddown_comment).to include("<li>")
      expect(comment.markeddown_comment).to include("<em>")
      excerpt = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.com")
      expect(excerpt).to_not include("li")
      expect(excerpt).to_not include("em")
      expect(excerpt).to include("example.com")
    end

    it "displays a few words around links in comments" do
      comment = create(:comment, comment: "This reminds me of [a great site](https://example.com) with more info. #{Faker::Lorem.sentences(number: 30).join(" ")}")
      excerpt = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.com")
      expect(excerpt).to include("with more")
      expect(excerpt.split.length).to be < 20
    end

    it "strips unpaired, invalid HTML tags" do
      html = '<p>i <strong>love <a href="https://example.com">example</a></p>'
      excerpt = helper.excerpt_fragment_around_link(html, "https://example.com")
      expect(excerpt).to_not include("strong")
      expect(excerpt).to include("example.com")
    end

    it "returns the first few words if the link is not present" do
      html = "Hello world. #{Faker::Lorem.sentences(number: 30).join(" ")} Removed."
      excerpt = helper.excerpt_fragment_around_link(html, "https://example.com")
      expect(excerpt).to_not include("Removed")
      expect(excerpt).to start_with("Hello world")
    end

    it "returns html_safe strings with markup escaped" do
      comment = create(:comment, comment: "<b>bold</b> [example](https://example.com) <i>after</i>")

      linked = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.com")
      unlinked = helper.excerpt_fragment_around_link(comment.markeddown_comment, "https://example.org")

      expect(linked).to be_html_safe
      expect(linked).to include("&lt;b&gt;bold", "&lt;i&gt;after")
      expect(linked).to include('<a href="https://example.com"')
      expect(unlinked).to be_html_safe
      expect(unlinked).to include("&lt;b&gt;bold", "&lt;i&gt;after")
    end
  end

  describe "link_to_different_page" do
    def stub_current_path(path)
      allow(helper).to receive(:request).and_return(double(path: path))
    end

    it "marks link as current when time suffix" do
      stub_current_path("/top/1w")
      result = helper.link_to_different_page("Top", "/top")
      expect(result).to have_css("a[aria-current='page']")
    end

    it "marks link as current when page suffix" do
      stub_current_path("/active/page/2")
      result = helper.link_to_different_page("Active", "/active")
      expect(result).to have_css("a[aria-current='page']")
    end

    it "marks link as current when both page and time suffix" do
      stub_current_path("/top/2m/page/23")
      result = helper.link_to_different_page("Top", "/top")
      expect(result).to have_css("a[aria-current='page']")
    end

    it "doesn't delete the /page/n from the link" do
      stub_current_path("/active")
      result = helper.link_to_different_page("Active", "/active/page/2")
      expect(result).to have_css("a[href='/active/page/2']")
    end

    it "doesn't delete the period from the link" do
      stub_current_path("/mod/flagged_stories/1d")
      result = helper.link_to_different_page("2d", "/mod/flagged_stories/2d")
      expect(result).to have_css("a[href='/mod/flagged_stories/2d']")
    end

    it "marks link as current when it removes the period" do
      stub_current_path("/mod/flagged_stories/1d")
      result = helper.link_to_different_page("flagged", "/mod/flagged_stories")
      expect(result).to have_css("a[aria-current='page']")
    end

    it "marks link as current if period matches" do
      stub_current_path("/mod/flagged_stories/1d")
      result = helper.link_to_different_page("1d", "/mod/flagged_stories/1d")
      expect(result).to have_css("a[aria-current='page']")
    end

    it "doesn't mark link as current with a different period" do
      stub_current_path("/mod/flagged_stories/1d")
      result = helper.link_to_different_page("2d", "/mod/flagged_stories/2d")
      expect(result).to_not have_css("a[aria-current='page']")
    end
  end

  describe "#page_numbers_for_pagination" do
    it "returns the right number of pages" do
      expect(helper.page_numbers_for_pagination(10, 1))
        .to eq([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])

      expect(helper.page_numbers_for_pagination(20, 1))
        .to eq([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, "...", 20])

      expect(helper.page_numbers_for_pagination(25, 1))
        .to eq([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, "...", 25])

      expect(helper.page_numbers_for_pagination(25, 10))
        .to eq([1, "...", 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, "...", 25])

      expect(helper.page_numbers_for_pagination(25, 20))
        .to eq([1, "...", 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25])
    end
  end

  describe "#page_count" do
    it "returns the right number of pages" do
      expect(page_count(49, 50)).to eq(1)
      expect(page_count(50, 50)).to eq(1)
      expect(page_count(51, 50)).to eq(2)
      expect(page_count(99, 50)).to eq(2)
      expect(page_count(100, 50)).to eq(2)
    end
  end

  describe "comment_score_for_user" do
    let(:comment) { create(:comment, create_votes: 3) }
    let(:user) { create(:user) }

    it "when user can see the score" do
      allow_any_instance_of(Comment).to receive(:show_score_to_user?).and_return(true)
      expect(helper.comment_score_for_user(comment, user)).to eq 4
    end

    it "when user cannot see the score" do
      allow_any_instance_of(Comment).to receive(:show_score_to_user?).and_return(false)
      expect(helper.comment_score_for_user(comment, user)).to eq "~"
    end

    it "when user is moderator" do
      expect(helper.comment_score_for_user(comment, create(:user, :moderator))).to eq 4
    end

    it "when no user" do
      allow_any_instance_of(Comment).to receive(:show_score_to_user?).and_return(true)
      expect(helper.comment_score_for_user(comment, nil)).to eq 4
    end

    it "when score is 1000" do
      comment.update(score: 1000)
      expect(helper.comment_score_for_user(comment, user)).to eq 1000
    end
  end

  describe "upvoter_score" do
    it "returns nil for non-integer scores" do
      expect(helper.upvoter_score("~")).to eq("~")
    end

    it "returns formatted score for integer scores" do
      expect(helper.upvoter_score(1000)).to eq "1K"
    end
  end
end
