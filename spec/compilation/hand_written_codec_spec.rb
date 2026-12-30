require 'spec_helper'

require 'jade'
require 'jade/module_loader'

module Jade
  describe 'a struct with its own decoder and encoder' do
    include_context 'with test compiler'

    before do
      test_compiler.require(<<~JADE.strip)
        module Accounts exposing (
          Login(..),
          Session(..),
          User(..),
          all,
          first,
          login_name,
          name,
          names,
          open_session,
          sign_up,
        )

        import Decode exposing (Decodable, Value)
        import Encode exposing (Encodable)


        struct User = {
          name: String,
          password: String
        }


        struct Team = { owner: User }


        struct Session = {
          id: Int,
          token: String
        }


        struct Login = { name: String }


        implements Encodable(Session) with
          encoder: (s) -> { Encode.object([Encode.field("id", Encode.int, s.id)]) }
        end


        implements Decodable(Login) with
          decoder: -> { Decode.succeed(^Login) |> Decode.required("login", Decode.string) }
        end


        implements Decodable(User) with
          decoder: -> {
            Decode.succeed(^User)
              |> Decode.required("login", Decode.string)
              |> Decode.required("secret", Decode.string)
          }
        end


        implements Encodable(User) with
          encoder: name_only
        end


        def name_only(u: User) -> Value
          Encode.object([Encode.field("name", Encode.string, u.name)])
        end


        def sign_up(login: String) -> User
          User(login, "hunter2")
        end


        def all(login: String) -> List(User)
          [sign_up(login)]
        end


        def first(login: String) -> Team
          Team(sign_up(login))
        end


        def name(user: User) -> String
          user.name
        end


        def open_session(token: String) -> Maybe(Session)
          Just(Session(1, token))
        end


        def login_name(login: Login) -> String
          login.name
        end


        def names(users: List(User)) -> List(String)
          List.map(users, name)
        end
      JADE
    end

    let(:wire) { { 'login' => 'ann', 'secret' => 'x' } }

    it 'is written to Ruby with its own encoder' do
      expect(Accounts.sign_up('ann')).to eq('name' => 'ann')
    end

    it 'uses its own encoder inside a list' do
      expect(Accounts.all('ann')).to eq(['name' => 'ann'])
    end

    it 'uses its own encoder inside another struct' do
      expect(Accounts.first('ann')).to eq('owner' => { 'name' => 'ann' })
    end

    it 'is read from Ruby with its own decoder' do
      expect(Accounts.name(wire)).to eq 'ann'
    end

    it 'uses its own decoder inside a list' do
      expect(Accounts.names([wire])).to eq ['ann']
    end

    it 'uses an encoder when it has no decoder' do
      expect(Accounts.open_session('x')).to eq('id' => 1)
    end

    it 'uses a decoder when it has no encoder' do
      expect(Accounts.login_name('login' => 'ann')).to eq 'ann'
    end
  end
end
