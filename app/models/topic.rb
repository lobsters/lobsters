class Topic < ApplicationRecord
  belongs_to :headline, class_name: "Story"
  has_many :stories, dependent: :restrict_with_exception

  validates :headline_id, uniqueness: true
end
