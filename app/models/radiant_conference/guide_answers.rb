module RadiantConference
  # The guided setup's answers, kept until everything is made (Guide).
  # There's one set, which administrators share. "was" has what the
  # conference was like when they began to change it.
  class GuideAnswers < ActiveRecord::Base
    self.table_name = "conference_setup_answers"
    serialize :answers, type: Hash, coder: JSON

    def self.current = order(:id).first || new
  end
end
