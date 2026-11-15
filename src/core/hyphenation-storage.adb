with Ada.Unchecked_Deallocation;

package body Hyphenation.Storage
  with SPARK_Mode => On,
       Refined_State => (State => Slots)
is
   use type Interfaces.Unsigned_64;
   type Trie_Access is access Trie;
   type Slot is record
      Data : Trie_Access;
      Generation : Interfaces.Unsigned_64 := 0;
   end record;
   type Slot_Array is array (Positive range <>) of Slot
     with Dynamic_Predicate => Slot_Array'First = 1;
   type Slot_Array_Access is access Slot_Array;
   Slots : Slot_Array_Access;
   procedure Free is new Ada.Unchecked_Deallocation
     (Trie, Trie_Access);
   procedure Free is new Ada.Unchecked_Deallocation (Slot_Array, Slot_Array_Access);

   function Valid (H : Handle) return Boolean is
     (Slots /= null and then H.Slot in Slots'Range
      and then Slots (H.Slot).Data /= null
      and then Slots (H.Slot).Generation = H.Generation);
   procedure Move (Source, Target : in out Slot)
     with Pre => Target.Data = null,
          Post => Source.Data = null
   is
   begin
      Target := Source;
      Source := (Data => null, Generation => 0);
   end Move;

   procedure Grow (Pick : out Natural; Ok : out Boolean)
     with Post => (if Ok then Slots /= null and then Pick in Slots'Range
                    and then Slots (Pick).Data = null
                    and then Slots (Pick).Generation = 0)
   is
      Old_Length : constant Natural := (if Slots = null then 0 else Slots'Length);
      More : Slot_Array_Access;
   begin
      Ok := False;
      Pick := 0;
      if Old_Length > Positive'Last / 2 then
         return;
      end if;
      begin
         More := new Slot_Array
           (1 .. (if Old_Length = 0 then 8 else 2 * Old_Length));
      exception
         when Storage_Error => return;
      end;
      if Slots /= null then
         for I in Slots'Range loop
            pragma Loop_Invariant
              (for all J in I .. More'Last => More (J).Data = null
                 and then More (J).Generation = 0);
            pragma Loop_Invariant
              (for all J in Slots'First .. I - 1 => Slots (J).Data = null);
            Move (Slots (I), More (I));
         end loop;
         Free (Slots);
      end if;
      Slots := More;
      Pick := Old_Length + 1;
      Ok := True;
   end Grow;

   procedure Adopt
     (Data : in out Trie_Access; H : out Handle; Ok : out Boolean)
     with Pre => Data /= null,
          Post => (if Ok then Data = null and Valid (H)
                   else Data /= null and H = No_Patterns)
   is
      Pick : Natural := 0;
      Grew : Boolean;
   begin
      H := No_Patterns;
      Ok := False;
      if Slots /= null then
         for I in Slots'Range loop
            if Slots (I).Data = null
              and then Slots (I).Generation < Interfaces.Unsigned_64'Last
            then
               Pick := I;
               exit;
            end if;
         end loop;
      end if;
      if Pick = 0 then
         Grow (Pick, Grew);
         if not Grew then
            return;
         end if;
      end if;
      --  Retire exhausted slots: an old handle must never become live again.
      pragma Assert (Slots (Pick).Generation < Interfaces.Unsigned_64'Last);
      Slots (Pick).Generation := Slots (Pick).Generation + 1;
      Slots (Pick).Data := Data;
      Data := null;
      H := (Pick, Slots (Pick).Generation);
      Ok := True;
   end Adopt;

   procedure Create
     (Text : String; Left, Right : Positive; H : out Handle; Ok : out Boolean)
   is
      Nodes, Pool : Natural;
      T : Trie_Access;
   begin
      H := No_Patterns;
      Ok := False;
      Measure (Text, Nodes, Pool);
      if Nodes = 0 then
         return;
      end if;
      begin
         T := new Trie (Nodes, Pool);
      exception
         when Storage_Error => return;
      end;
      Build (Text, Left, Right, T.all, Ok);
      if Ok then
         Adopt (T, H, Ok);
      end if;
      Free (T);
   end Create;

   procedure Hyphenate
     (H : Handle; Word : Code_Array; Breaks : out Break_Array)
   is
   begin
      if Valid (H) then
         Hyphenation.Hyphenate (Slots (H.Slot).Data.all, Word, Breaks);
      else
         Breaks := (others => False);
      end if;
   end Hyphenate;

   procedure Release (H : in out Handle) is
   begin
      if Valid (H) then
         Free (Slots (H.Slot).Data);
      end if;
      H := No_Patterns;
   end Release;
end Hyphenation.Storage;
