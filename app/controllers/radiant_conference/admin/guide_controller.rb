module RadiantConference
  module Admin
    # The conference's guided setup (Guide): a question to a page, then the
    # list of what would be made. Administrators only.
    class GuideController < ::ApplicationController
      include RadiantReader::AdminPages
      helper GuideHelper

      before_action { @guide = Guide.new }
      before_action :begun, only: %i[show update create]
      before_action :find_question, only: %i[show update]

      def continue = redirect_to(@guide.started? ? admin_conference_guide_question_path(@guide.next_to_do) : admin_conference_setup_path)

      def start
        mode = params[:mode].to_s
        from = case mode
               when "new" then nil
               when "change" then Conference.current or raise ActiveRecord::RecordNotFound
               when "reuse" then FinishedConference.reusable or raise ActiveRecord::RecordNotFound
               when "copy" then Conference.new(Guide.past.find { _1.id == params[:from].to_i } || raise(ActiveRecord::RecordNotFound))
               else raise ActiveRecord::RecordNotFound
               end
        Guide.start!(mode, from:)
        redirect_to admin_conference_guide_question_path("about"), status: :see_other
      end

      def show
        redirect_to admin_conference_guide_question_path(@guide.next_to_do) unless @guide.reached?(@question)
      end

      # Every button keeps what was typed. Only Next needs it to be right.
      def update
        @guide.save(@question, params) unless @question == "check"
        to = params[:go].to_s
        if to == "back" then to = @guide.before(@question)
        elsif to == "stay" then to = @question
        elsif !Guide::QUESTIONS.include?(to)
          @problems = @guide.problems(@question)
          return render(:show, status: :unprocessable_entity) if @problems.any?

          to = @guide.after(@question)
        end
        to = @guide.next_to_do unless @guide.reached?(to)
        redirect_to admin_conference_guide_question_path(to), status: :see_other
      end

      def create
        return redirect_to(admin_conference_guide_question_path(@guide.next_to_do), status: :see_other) unless @guide.next_to_do == "check"

        change = @guide.change?
        @problems = @guide.create!
        if @problems.any?
          @guide = Guide.new
          @question = "check"
          return render(:show, status: :unprocessable_entity)
        end

        flash[:notice] = gt(change ? "changed" : "made")
        redirect_to admin_conference_setup_path, status: :see_other
      end

      def forget
        @guide.forget!
        redirect_to admin_conference_setup_path, status: :see_other
      end

      # For the page and registrars' boxes, as <option>s.
      def pages = options(RadiantMembershipManager::SetupGuide.pages(params[:q]).map { |path, titles| [path, titles] })

      def readers
        words = params[:q].to_s.strip.downcase.split
        return options([]) if words.join.length < 2

        found = words.reduce(RadiantReader::Reader.all) do |some, word|
          like = "%#{RadiantReader::Reader.sanitize_sql_like(word)}%"
          some.where("LOWER(name) LIKE :like OR LOWER(forename) LIKE :like OR LOWER(surname) LIKE :like OR LOWER(email) LIKE :like", like:)
        end
        options(found.order(:surname, :forename, :id).limit(12).map { [Guide.reader_line(_1), _1.email] })
      end

      private

      def gt(key, **) = t("conference_extension.guide.#{key}", **)

      def options(found)
        render html: helpers.safe_join(found.map { |value, words| helpers.tag.option(words, value:) }), layout: false
      end

      def begun
        return if @guide.started? && !@guide.stale?

        if @guide.stale?
          @guide.forget!
          flash[:error] = gt("stale")
        end
        redirect_to admin_conference_setup_path, status: :see_other
      end

      def find_question
        @question = params[:id].to_s
        raise ActiveRecord::RecordNotFound unless Guide::QUESTIONS.include?(@question)
      end
    end
  end
end
