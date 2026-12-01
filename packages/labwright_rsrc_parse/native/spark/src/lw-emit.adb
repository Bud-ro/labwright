with Lw.Envelope;
with Lw.Zlib;

package body Lw.Emit is

   use Lw.Octets;
   use Lw.Tables;

   Max_Target_At : constant := 2 ** 34;

   procedure Check_Edits (Edits : Edit_Table; Payloads_Length : Offset; Result : out Tables.Status; Detail : out U64)
   is
      Taken : Offset := 0;
   begin
      Detail := 0;
      Result := Ok;
      for I in Edits'Range loop
         pragma Loop_Invariant (Taken <= Payloads_Length);
         if Offset (Edits (I).Len) > Payloads_Length - Taken then
            Detail := U64 (I);
            Result := Edit_Payload_Out_Of_Range;
            return;
         end if;
         Taken := Taken + Offset (Edits (I).Len);
      end loop;
   end Check_Edits;

   function Deflates (Item : Edit) return Boolean is ((Item.Flags and Edit_Flag_Deflate) /= 0);

   procedure Deflate_Capacity (Edits : Edit_Table; Capacity : out Offset; Result : out Tables.Status) is
      Bound : I64;
   begin
      Capacity := 0;
      Result := Ok;
      for I in Edits'Range loop
         pragma Loop_Invariant (Capacity <= Max_Deflate_Capacity);
         if Deflates (Edits (I)) then
            Bound := Zlib.Deflate_Bound (Offset (Edits (I).Len));
            if Bound < 0 or else Bound > Max_Deflate_Capacity - Envelope.Stream_At - Capacity then
               Result := Out_Of_Memory;
               return;
            end if;
            Capacity := Capacity + Envelope.Stream_At + Bound;
         end if;
      end loop;
   end Deflate_Capacity;

   procedure Prepare
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sec_Rels    : U32_Table;
      Edits       : Edit_Table;
      Payloads    : Bytes;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Result      : out Tables.Status;
      Detail      : out U64)
   is
      Taken         : Offset := 0;
      Used          : Offset := 0;
      Length        : Offset;
      Capacity      : Offset;
      Produced      : I64;
      Descriptor_At : Offset;
   begin
      Detail := 0;
      if Order'Length /= Edits'Length
        or else Edit_Plans'Length /= Edits'Length
        or else Edits'Length > U32_Last
        or else Sorted'Length /= Sec_Rels'Length
        or else Descriptors'Length /= L.Descriptor_Count
      then
         Detail := Fault'Pos (Bad_Counts);
         Result := Internal_Fault;
         return;
      end if;
      for I in Edits'Range loop
         Order (I) := (Key => Edits (I).Sec_Rel, Value => U32 (I));
      end loop;
      Keyed.Sort (Order);
      for I in Position range 1 .. Order'Length - 1 loop
         if Order (I - 1).Key = Order (I).Key then
            Detail := U64 (Order (I).Key);
            Result := Duplicate_Edit;
            return;
         end if;
      end loop;
      for I in Edits'Range loop
         pragma Loop_Invariant (Taken <= Payloads'Length and then Used <= Deflated'Length);
         Length := Offset (Edits (I).Len);
         if Length > Payloads'Length - Taken then
            Detail := U64 (I);
            Result := Edit_Payload_Out_Of_Range;
            return;
         end if;
         if Deflates (Edits (I)) then
            Capacity := Deflated'Length - Used;
            if Capacity < Envelope.Stream_At then
               Detail := Fault'Pos (Bad_Counts);
               Result := Internal_Fault;
               return;
            end if;
            Capacity := Capacity - Envelope.Stream_At;
            Zlib.Deflate (Payloads, Taken, Length, Deflated, Used + Envelope.Stream_At, Capacity, Produced);
            if Produced = Zlib.Out_Of_Memory then
               Result := Out_Of_Memory;
               return;
            end if;
            if Produced < 0 or else Produced > Capacity then
               Detail := Fault'Pos (Deflate_Failed);
               Result := Internal_Fault;
               return;
            end if;
            Put_Be32 (Deflated, Used, Edits (I).Len);
            Edit_Plans (I) :=
              (Source_At => Used, Length => Envelope.Stream_At + Produced, Flags => Plan_Deflated);
            Used := Used + Envelope.Stream_At + Produced;
         else
            Edit_Plans (I) := (Source_At => Taken, Length => Length, Flags => 0);
         end if;
         Taken := Taken + Length;
      end loop;
      for I in Sec_Rels'Range loop
         Sorted (I) := (Key => Sec_Rels (I), Value => 0);
      end loop;
      Keyed.Sort (Sorted);
      for I in 0 .. L.Descriptor_Count - 1 loop
         Descriptor_At := L.Descriptors_At + I * Container.Descriptor_Size;
         Descriptors (I) :=
           (Key   => Be32 (File, L.Info_At + Descriptor_At + Container.Descriptor_Sec_Rel_At),
            Value => U32 (Descriptor_At));
      end loop;
      Keyed.Sort (Descriptors);
      Result := Ok;
   end Prepare;

   procedure Advance (Position : in out Offset; Piece : Segment; Fits : out Boolean) with
     Pre  => Position <= Max_File_Bytes,
     Post =>
       Position <= Max_File_Bytes
       and then Position >= Position'Old
       and then
         (if Fits
          then
            Piece.Length in 0 .. Max_File_Bytes
            and then
              Position = Position'Old + Piece.Length + (if Carries_Section (Piece) then Container.Word_Size else 0)
          else Position = Position'Old)
   is
      Step : Offset;
   begin
      Fits := False;
      if Piece.Length not in 0 .. Max_File_Bytes then
         return;
      end if;
      Step := Piece.Length + (if Carries_Section (Piece) then Container.Word_Size else 0);
      if Step > Max_File_Bytes - Position then
         return;
      end if;
      Position := Position + Step;
      Fits := True;
   end Advance;

   type Cursor is record
      Position : Offset;
      Count    : Offset;
      Overflow : Boolean;
   end record;

   function Steady (State : Cursor; Pieces : Segments) return Boolean is
     (State.Position <= Max_File_Bytes and then State.Count <= Pieces'Length);

   procedure Append (Pieces : in out Segments; State : in out Cursor; Piece : Segment) with
     Pre  => Steady (State, Pieces),
     Post =>
       Steady (State, Pieces)
       and then (if State.Overflow'Old then State.Overflow)
       and then (for all I in 0 .. State.Count'Old - 1 => Pieces (I) = Pieces'Old (I))
       and then
         (if not State.Overflow
          then
            State.Count = State.Count'Old + 1
            and then Pieces (State.Count'Old) = Piece
            and then Piece.Length in 0 .. Max_File_Bytes
            and then
              State.Position
              = State.Position'Old + Piece.Length + (if Carries_Section (Piece) then Container.Word_Size else 0)
          else State.Count = State.Count'Old)
   is
      Fits : Boolean;
   begin
      if State.Overflow then
         return;
      end if;
      if State.Count = Pieces'Length then
         State.Overflow := True;
         return;
      end if;
      Advance (State.Position, Piece, Fits);
      if not Fits then
         State.Overflow := True;
         return;
      end if;
      Pieces (State.Count) := Piece;
      State.Count := State.Count + 1;
   end Append;

   function Tiles_So_Far
     (File : Bytes; L : Container.Info_Layout; Pieces : Segments; Count : Offset; Read : Offset) return Boolean
   is (Count <= Pieces'Length
       and then L.Data_Offset + Read <= L.Info_At
       and then (for all I in 0 .. Count - 1 => From_File (Pieces (I)))
       and then
         (for all I in 0 .. Count - 1 =>
            First_At (Pieces (I)) = (if I = 0 then L.Data_Offset else End_At (Pieces (I - 1)))
            and then End_At (Pieces (I)) <= L.Info_At
            and then
              (if Carries_Section (Pieces (I))
               then
                 Offset (Pieces (I).Sec_Rel) = First_At (Pieces (I)) - L.Data_Offset
                 and then Pieces (I).Length = Word (File, First_At (Pieces (I)))))
       and then (if Count = 0 then Read = 0 else End_At (Pieces (Count - 1)) = L.Data_Offset + Read))
   with Ghost, Pre => Container.Valid_Layout (File, L);

   procedure Append_Tile
     (File   : Bytes;
      L      : Container.Info_Layout;
      Pieces : in out Segments;
      State  : in out Cursor;
      Piece  : Segment;
      Read   : Offset;
      Next   : Offset)
   with
     Pre  =>
       Container.Valid_Layout (File, L)
       and then Steady (State, Pieces)
       and then Read <= Next
       and then L.Data_Offset + Next <= L.Info_At
       and then From_File (Piece)
       and then First_At (Piece) = L.Data_Offset + Read
       and then End_At (Piece) = L.Data_Offset + Next
       and then
         (if Carries_Section (Piece)
          then
            Offset (Piece.Sec_Rel) = Read
            and then Piece.Length = Word (File, L.Data_Offset + Read)),
     Post =>
       Steady (State, Pieces)
       and then (if State.Overflow'Old then State.Overflow)
       and then
         (if not State.Overflow
          then
            State.Position = State.Position'Old + (Next - Read)
            and then
              (if Tiles_So_Far (File, L, Pieces'Old, State.Count'Old, Read)
               then Tiles_So_Far (File, L, Pieces, State.Count, Next)))
   is
   begin
      Append (Pieces, State, Piece);
   end Append_Tile;

   function Described (Descriptors : Keyed.Pairs; Key : U32) return Boolean is
      Found : constant Offset := Keyed.Lower_Bound (Descriptors, Key);
   begin
      return Found < Descriptors'Length and then Descriptors (Found).Key = Key;
   end Described;

   procedure Visit
     (File       : Bytes;
      L          : Container.Info_Layout;
      Order      : Keyed.Pairs;
      Realign    : Boolean;
      Key        : U32;
      Edit_Plans : in out Plans;
      Pieces     : in out Segments;
      State      : in out Cursor;
      Read       : in out Offset;
      Shifted    : in out Boolean;
      Stop       : out Boolean)
   with
     Pre  =>
       Container.Valid_Layout (File, L) and then Steady (State, Pieces) and then Read <= L.Info_At - L.Data_Offset,
     Post =>
       Steady (State, Pieces)
       and then Read <= L.Info_At - L.Data_Offset
       and then (if State.Overflow'Old then State.Overflow)
       and then
         (if Order'Length = 0
            and then not State.Overflow
            and then not Shifted'Old
            and then State.Position'Old = Read'Old
          then
            not Shifted
            and then State.Position = Read
            and then
              (if Tiles_So_Far (File, L, Pieces'Old, State.Count'Old, Read'Old)
               then Tiles_So_Far (File, L, Pieces, State.Count, Read)))
   is
      Data_At   : constant Offset := L.Data_Offset;
      Data_Size : constant Offset := L.Info_At - L.Data_Offset;
      Sec_Rel   : constant Offset := Offset (Key);
      Stored    : Offset;
      Piece     : Segment;
      Found     : Offset;
      Chosen    : Offset;
   begin
      Stop := False;
      if Sec_Rel < Read or else Sec_Rel > Data_Size - Container.Word_Size then
         return;
      end if;
      Stored := Word (File, Data_At + Sec_Rel);
      if Read < Sec_Rel and then not (Shifted and then Realign) then
         Append_Tile
           (File,
            L,
            Pieces,
            State,
            (Source_At => Data_At + Read, Length => Sec_Rel - Read, Sec_Rel => 0, Kind => Segment_Gap),
            Read,
            Sec_Rel);
      end if;
      Read := Sec_Rel;
      if Stored > Data_Size - Container.Word_Size - Sec_Rel then
         Stop := True;
         return;
      end if;
      if Shifted and then Realign and then State.Position mod Alignment /= 0 then
         Append
           (Pieces,
            State,
            (Source_At => 0,
             Length    => Alignment - State.Position mod Alignment,
             Sec_Rel   => 0,
             Kind      => Segment_Padding));
      end if;
      Piece :=
        (Source_At => Data_At + Sec_Rel + Container.Word_Size,
         Length    => Stored,
         Sec_Rel   => Key,
         Kind      => Segment_Stored);
      Found := Keyed.Lower_Bound (Order, Key);
      if Found < Order'Length and then Order (Found).Key = Key then
         Chosen := Offset (Order (Found).Value);
         if Chosen < Edit_Plans'Length then
            Edit_Plans (Chosen).Flags := Edit_Plans (Chosen).Flags or Plan_Used;
            Piece.Source_At := Edit_Plans (Chosen).Source_At;
            Piece.Length := Edit_Plans (Chosen).Length;
            Piece.Kind :=
              (if (Edit_Plans (Chosen).Flags and Plan_Deflated) /= 0 then Segment_Deflated else Segment_Payload);
         end if;
         Append (Pieces, State, Piece);
      else
         Append_Tile (File, L, Pieces, State, Piece, Sec_Rel, Sec_Rel + Container.Word_Size + Stored);
      end if;
      if Piece.Length /= Stored then
         Shifted := True;
      end if;
      Read := Sec_Rel + Container.Word_Size + Stored;
   end Visit;

   procedure Plan_Segments
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sorted      : Keyed.Pairs;
      Order       : Keyed.Pairs;
      Edits       : Edit_Table;
      Edit_Plans  : in out Plans;
      Descriptors : Keyed.Pairs;
      Realign     : Boolean;
      Pieces      : in out Segments;
      Count       : out Offset;
      Size        : out Offset;
      Result      : out Tables.Status;
      Detail      : out U64)
   is
      Data_Size     : constant Offset := L.Info_At - L.Data_Offset;
      Final_Sec_Rel : constant Optional_Offset := Container.Final_Entry_Sec_Rel (File, L);
      State         : Cursor := (Position => 0, Count => 0, Overflow => False);
      Read          : Offset := 0;
      Shifted       : Boolean := False;
      Have_Previous : Boolean := False;
      Previous      : U32 := 0;
      Key           : U32;
      Stop          : Boolean;
      Moved         : Offset := 0;
      Fits          : Boolean;
   begin
      Size := 0;
      Detail := 0;
      for I in Edit_Plans'Range loop
         Edit_Plans (I).Flags := Edit_Plans (I).Flags and not Plan_Used;
      end loop;
      for I in Sorted'Range loop
         pragma Loop_Invariant (Steady (State, Pieces) and then Read <= Data_Size);
         pragma Loop_Invariant
           (if Order'Length = 0 and then not State.Overflow
            then
              not Shifted
              and then State.Position = Read
              and then Tiles_So_Far (File, L, Pieces, State.Count, Read));
         Key := Sorted (I).Key;
         if not (Have_Previous and then Previous = Key) then
            Have_Previous := True;
            Previous := Key;
            Visit (File, L, Order, Realign, Key, Edit_Plans, Pieces, State, Read, Shifted, Stop);
            exit when Stop;
         end if;
      end loop;
      pragma Assert
        (if Order'Length = 0 and then not State.Overflow
         then not Shifted and then Tiles_So_Far (File, L, Pieces, State.Count, Read));
      if Read < Data_Size and then not (Shifted and then Realign) then
         Append_Tile
           (File,
            L,
            Pieces,
            State,
            (Source_At => L.Data_Offset + Read, Length => Data_Size - Read, Sec_Rel => 0, Kind => Segment_Gap),
            Read,
            Data_Size);
         Read := Data_Size;
      end if;
      pragma Assert (if Order'Length = 0 and then not State.Overflow then Read = Data_Size);
      pragma Assert
        (if Order'Length = 0 and then not State.Overflow
         then Tiles_So_Far (File, L, Pieces, State.Count, Data_Size));
      Count := State.Count;
      for I in Edits'Range loop
         if I >= Edit_Plans'Length or else (Edit_Plans (I).Flags and Plan_Used) = 0 then
            Detail := U64 (Edits (I).Sec_Rel);
            Result := No_Section_To_Edit;
            return;
         end if;
      end loop;
      if State.Overflow or else L.Data_Offset + State.Position + L.Info_Length > Max_File_Bytes then
         Result := Too_Large;
         return;
      end if;
      pragma Assert (if Order'Length = 0 then Tiles_Data (File, L, Pieces, Count));
      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (Moved <= Max_File_Bytes);
         if Carries_Section (Pieces (I))
           and then Moved /= Offset (Pieces (I).Sec_Rel)
           and then not Described (Descriptors, Pieces (I).Sec_Rel)
           and then Final_Sec_Rel /= Offset (Pieces (I).Sec_Rel)
         then
            Detail := U64 (Pieces (I).Sec_Rel);
            Result := Unaccounted_Move;
            return;
         end if;
         Advance (Moved, Pieces (I), Fits);
         if not Fits then
            Result := Too_Large;
            return;
         end if;
      end loop;
      Size := Bytes_Header_Size + L.Data_Offset + State.Position + L.Info_Length;
      Result := Ok;
   end Plan_Segments;

   procedure Patch (Target : in out Bytes; At_Offset : Offset; Value : U32) with
     Post =>
       (if Fits (Target, At_Offset, Be32_Size)
        then Be32 (Target, At_Offset) = Value and then Unchanged_Outside (Target'Old, Target, At_Offset, Be32_Size)
        else Target = Target'Old)
   is
   begin
      if Fits (Target, At_Offset, Be32_Size) then
         Put_Be32 (Target, At_Offset, Value);
      end if;
   end Patch;

   function Mirrors (File : Bytes; L : Container.Info_Layout; Info_Out_At : Offset; Block : Bytes) return Boolean is
     (Info_Out_At = Bytes_Header_Size + L.Info_At and then Block'Length = Bytes_Header_Size + File'Length)
   with Ghost;

   function Keeps_Agreement (File : Bytes; Before : Bytes; After : Bytes) return Boolean is
     (Before'Length = After'Length
      and then (for all K in File'Range => (if Agrees_At (File, Before, K) then Agrees_At (File, After, K))))
   with Ghost, Pre => Before'Length = Bytes_Header_Size + File'Length;

   procedure Agreement_Kept
     (File : Bytes; Before : Bytes; After : Bytes; From : Offset; To : Offset; Applies : Boolean)
   with
     Ghost,
     Pre  =>
       (if Applies
        then
          To <= File'Length
          and then Before'Length = Bytes_Header_Size + File'Length
          and then Keeps_Agreement (File, Before, After)
          and then Agrees (File, Before, From, To)),
     Post => (if Applies then Agrees (File, After, From, To))
   is
   begin
      null;
   end Agreement_Kept;

   procedure Agreement_Untouched
     (File      : Bytes;
      Before    : Bytes;
      After     : Bytes;
      From      : Offset;
      To        : Offset;
      At_Offset : Offset;
      Count     : Offset;
      Applies   : Boolean)
   with
     Ghost,
     Pre  =>
       (if Applies
        then
          To <= File'Length
          and then Before'Length = Bytes_Header_Size + File'Length
          and then Fits (File, At_Offset, Count)
          and then At_Offset + Count <= From
          and then Unchanged_Outside (Before, After, Bytes_Header_Size + At_Offset, Count)
          and then Agrees (File, Before, From, To)),
     Post => (if Applies then Agrees (File, After, From, To))
   is
   begin
      null;
   end Agreement_Untouched;

   procedure Agreement_Extended
     (File : Bytes; Before : Bytes; After : Bytes; Upto : Offset; Count : Offset; Applies : Boolean)
   with
     Ghost,
     Pre  =>
       (if Applies
        then
          Fits (File, Upto, Count)
          and then Before'Length = Bytes_Header_Size + File'Length
          and then After'Length = Before'Length
          and then Agrees (File, Before, 0, Upto)
          and then Unchanged_Outside (Before, After, Bytes_Header_Size + Upto, Count)
          and then Same_Bytes (File, Upto, After, Bytes_Header_Size + Upto, Count)),
     Post => (if Applies then Agrees (File, After, 0, Upto + Count))
   is
   begin
      if Applies then
         for K in Upto .. Upto + Count - 1 loop
            pragma Assert (After (Bytes_Header_Size + Upto + (K - Upto)) = File (Upto + (K - Upto)));
            pragma Loop_Invariant (for all J in Upto .. K => Agrees_At (File, After, J));
         end loop;
      end if;
   end Agreement_Extended;

   procedure Agreement_Copied (File : Bytes; Block : Bytes; From : Offset; Count : Offset; Applies : Boolean) with
     Ghost,
     Pre  =>
       (if Applies
        then
          Fits (File, From, Count)
          and then Block'Length = Bytes_Header_Size + File'Length
          and then Same_Bytes (File, From, Block, Bytes_Header_Size + From, Count)),
     Post => (if Applies then Agrees (File, Block, From, From + Count))
   is
   begin
      if Applies then
         for K in From .. From + Count - 1 loop
            pragma Assert (Block (Bytes_Header_Size + From + (K - From)) = File (From + (K - From)));
            pragma Loop_Invariant (for all J in From .. K => Agrees_At (File, Block, J));
         end loop;
      end if;
   end Agreement_Copied;

   procedure Word_Agrees
     (File : Bytes; From : Offset; Before : Bytes; After : Bytes; Value : U32; Applies : Boolean)
   with
     Ghost,
     Pre  =>
       (if Applies
        then
          Fits (File, From, Be32_Size)
          and then Before'Length = Bytes_Header_Size + File'Length
          and then After'Length = Before'Length
          and then Be32 (File, From) = Value
          and then Be32 (After, Bytes_Header_Size + From) = Value
          and then Unchanged_Outside (Before, After, Bytes_Header_Size + From, Be32_Size)),
     Post =>
       (if Applies
        then
          Keeps_Agreement (File, Before, After)
          and then Same_Bytes (File, From, After, Bytes_Header_Size + From, Be32_Size))
   is
   begin
      if Applies then
         Same_Word_Same_Bytes (File, From, After, Bytes_Header_Size + From);
         for K in From .. From + Be32_Size - 1 loop
            pragma Assert (After (Bytes_Header_Size + From + (K - From)) = File (From + (K - From)));
            pragma Loop_Invariant (for all J in From .. K => Agrees_At (File, After, J));
         end loop;
      end if;
   end Word_Agrees;

   procedure Rebind
     (File        : Bytes;
      L           : Container.Info_Layout;
      Descriptors : Keyed.Pairs;
      Key         : U32;
      Moved       : U32;
      Info_Out_At : Offset;
      Block       : in out Bytes)
   with
     Pre  => Container.Valid_Layout (File, L) and then Info_Out_At <= Max_Target_At,
     Post =>
       (for all J in Block'Range => (if J < Info_Out_At then Block (J) = Block'Old (J)))
       and then
         (if Mirrors (File, L, Info_Out_At, Block) and then Moved = Key
          then Keeps_Agreement (File, Block'Old, Block))
   is
      Described     : Offset := Keyed.Lower_Bound (Descriptors, Key);
      Descriptor_At : Offset;
      Sec_Rel_At    : Offset;
      Same          : constant Boolean := Mirrors (File, L, Info_Out_At, Block) and then Moved = Key with Ghost;
   begin
      while Described < Descriptors'Length and then Descriptors (Described).Key = Key loop
         pragma Loop_Invariant (for all J in Block'Range => (if J < Info_Out_At then Block (J) = Block'Loop_Entry (J)));
         pragma Loop_Invariant (if Same then Keeps_Agreement (File, Block'Loop_Entry, Block));
         pragma Loop_Variant (Increases => Described);
         Descriptor_At := Offset (Descriptors (Described).Value);
         if Descriptor_At <= L.Info_Length - Container.Descriptor_Size then
            Sec_Rel_At := L.Info_At + Descriptor_At + Container.Descriptor_Sec_Rel_At;
            if Be32 (File, Sec_Rel_At) = Key then
               declare
                  Before : constant Bytes := Block with Ghost;
               begin
                  Patch (Block, Info_Out_At + Descriptor_At + Container.Descriptor_Sec_Rel_At, Moved);
                  Word_Agrees (File, Sec_Rel_At, Before, Block, Moved, Same);
               end;
            end if;
         end if;
         Described := Described + 1;
      end loop;
      if Container.Final_Entry_Sec_Rel (File, L) = Offset (Key) then
         declare
            Before : constant Bytes := Block with Ghost;
         begin
            Patch (Block, Info_Out_At + L.Name_Table_At + Container.Name_Table_Sec_Rel_At, Moved);
            Word_Agrees
              (File, L.Info_At + L.Name_Table_At + Container.Name_Table_Sec_Rel_At, Before, Block, Moved, Same);
         end;
      end if;
   end Rebind;

   procedure Put_Piece
     (File      : Bytes;
      Payloads  : Bytes;
      Deflated  : Bytes;
      Piece     : Segment;
      Block     : in out Bytes;
      At_Offset : Offset;
      Written   : out Boolean)
   with
     Pre  => At_Offset <= Max_Target_At and then Piece.Length in 0 .. Max_File_Bytes,
     Post =>
       Unchanged_Outside (Block'Old, Block, At_Offset, Piece.Length)
       and then
         (if Written and then From_File (Piece)
          then
            Fits (File, Piece.Source_At, Piece.Length)
            and then Fits (Block, At_Offset, Piece.Length)
            and then Same_Bytes (File, Piece.Source_At, Block, At_Offset, Piece.Length))
   is
      Length : constant Offset := Piece.Length;
      From   : Offset;
   begin
      Written := False;
      if not Fits (Block, At_Offset, Length) then
         return;
      end if;
      if Piece.Kind = Segment_Padding then
         Fill_Zero (Block, At_Offset, Length);
         Written := True;
         return;
      end if;
      if Piece.Source_At not in 0 .. Max_Offset then
         return;
      end if;
      From := Piece.Source_At;
      if Piece.Kind = Segment_Payload then
         if Fits (Payloads, From, Length) then
            Copy (Payloads, From, Block, At_Offset, Length);
            Written := True;
         end if;
      elsif Piece.Kind = Segment_Deflated then
         if Fits (Deflated, From, Length) then
            Copy (Deflated, From, Block, At_Offset, Length);
            Written := True;
         end if;
      elsif Fits (File, From, Length) then
         Copy (File, From, Block, At_Offset, Length);
         Written := True;
      end if;
   end Put_Piece;

   function Reaches (L : Container.Info_Layout; Pieces : Segments; Index : Offset; Moved : Offset) return Boolean is
     (L.Data_Offset + Moved = (if Index = 0 then L.Data_Offset else End_At (Pieces (Index - 1))))
   with
     Ghost,
     Pre =>
       Index <= Pieces'Length
       and then Moved <= Max_File_Bytes
       and then L.Data_Offset <= U32_Last
       and then (if Index > 0 then From_File (Pieces (Index - 1)));

   procedure Size_Word_Kept
     (File : Bytes; L : Container.Info_Layout; Sized : Bytes; Block : Bytes; Total : U32; Applies : Boolean)
   with
     Ghost,
     Pre  =>
       Container.Valid_Layout (File, L)
       and then
         (if Applies
          then
            Block'Length = Bytes_Header_Size + File'Length
            and then Sized'Length = Block'Length
            and then Offset (Total) = L.Info_At - L.Data_Offset
            and then Be32 (Sized, Bytes_Header_Size + Container.Data_Size_At) = Total
            and then
              Unchanged_Outside
                (Sized, Block, Bytes_Header_Size + L.Data_Offset, Block'Length - Bytes_Header_Size - L.Data_Offset)
            and then Agrees (File, Block, 0, File'Length)),
     Post =>
       (if Applies
        then
          Word (Block, Bytes_Header_Size + Container.Data_Size_At) = L.Info_At - L.Data_Offset
          and then (if Canonical (File, L) then Identical (File, Block)))
   is
      Word_At : constant Offset := Bytes_Header_Size + Container.Data_Size_At;
   begin
      if Applies then
         pragma Assert (Same_Bytes (Sized, Word_At, Block, Word_At, Be32_Size));
         Same_Bytes_Same_Word (Sized, Word_At, Block, Word_At);
         pragma Assert (Be32 (Block, Word_At) = Total);
         pragma Assert (U32 (Word (Block, Word_At)) = Total);
         pragma Assert (Word (Block, Word_At) = Offset (Total));
         if Canonical (File, L) then
            Same_Word_Same_Bytes (File, Container.Data_Size_At, Block, Word_At);
            pragma Assert
              (for all I in Offset range 0 .. Be32_Size - 1 =>
                 Block (Word_At + I) = File (Container.Data_Size_At + I));
            pragma Assert
              (for all K in Offset range Container.Data_Size_At .. Container.Data_Size_At + Be32_Size - 1 =>
                 Block (Word_At + (K - Container.Data_Size_At)) = File (Container.Data_Size_At + (K - Container.Data_Size_At)));
            pragma Assert (for all K in File'Range => Agrees_At (File, Block, K));
         end if;
      end if;
   end Size_Word_Kept;

   procedure Fill
     (File        : Bytes;
      L           : Container.Info_Layout;
      Payloads    : Bytes;
      Deflated    : Bytes;
      Descriptors : Keyed.Pairs;
      Pieces      : Segments;
      Block       : in out Bytes;
      Filled      : out Boolean)
   is
      Data_At  : constant Offset := Bytes_Header_Size + L.Data_Offset;
      Tiled    : constant Boolean := Tiles_Data (File, L, Pieces, Pieces'Length) with Ghost;
      Total    : Offset := 0;
      Moved    : Offset := 0;
      Start    : Offset;
      Info_Out : Offset;
      Fits     : Boolean;
      Written  : Boolean;
      Sized    : Bytes (Block'Range) with Ghost;
   begin
      Filled := False;
      for I in Pieces'Range loop
         pragma Loop_Invariant (Total <= Max_File_Bytes);
         pragma Loop_Invariant (if Tiled then Reaches (L, Pieces, I, Total));
         Advance (Total, Pieces (I), Fits);
         if not Fits then
            return;
         end if;
      end loop;
      pragma Assert (if Tiled then L.Data_Offset + Total = L.Info_At);
      if L.Data_Offset + Total + L.Info_Length > Max_File_Bytes
        or else Block'Length /= Bytes_Header_Size + L.Data_Offset + Total + L.Info_Length
      then
         return;
      end if;
      Info_Out := L.Data_Offset + Total;
      Put_Host_U64 (Block, 0, U64 (Block'Length));
      Copy (File, 0, Block, Bytes_Header_Size, L.Data_Offset);
      pragma Assert (if Tiled then Agrees (File, Block, 0, L.Data_Offset));
      declare
         Before : constant Bytes := Block with Ghost;
      begin
         Put_Be32 (Block, Bytes_Header_Size + Container.Info_Offset_At, U32 (Info_Out));
         Word_Agrees (File, Container.Info_Offset_At, Before, Block, U32 (Info_Out), Tiled);
      end;
      pragma Assert (if Tiled then Agrees (File, Block, 0, L.Data_Offset));
      Put_Be32 (Block, Bytes_Header_Size + Container.Data_Size_At, U32 (Total));
      pragma Assert (if Tiled then Agrees (File, Block, 0, L.Data_Offset));
      Sized := Block;
      Copy (File, L.Info_At, Block, Bytes_Header_Size + Info_Out, L.Info_Length);
      pragma Assert (if Tiled then Agrees (File, Block, 0, L.Data_Offset));
      Agreement_Copied (File, Block, L.Info_At, L.Info_Length, Tiled);
      pragma Assert (if Tiled then Agrees (File, Block, L.Info_At, File'Length));
      for I in Pieces'Range loop
         pragma Loop_Invariant (Moved <= Max_File_Bytes);
         pragma Loop_Invariant (Unchanged_Outside (Sized, Block, Data_At, Block'Length - Data_At));
         pragma Loop_Invariant
           (if Tiled
            then
              Reaches (L, Pieces, I, Moved)
              and then Agrees (File, Block, 0, L.Data_Offset + Moved)
              and then Agrees (File, Block, L.Info_At, File'Length));
         Start := Moved;
         Advance (Moved, Pieces (I), Fits);
         if not Fits then
            return;
         end if;
         pragma Assert
           (if Tiled
            then
              First_At (Pieces (I)) = L.Data_Offset + Start
              and then End_At (Pieces (I)) = L.Data_Offset + Moved);
         if Carries_Section (Pieces (I)) then
            pragma Assert (if Tiled then Offset (Pieces (I).Sec_Rel) = Start);
            pragma Assert (if Tiled then U32 (Start) = Pieces (I).Sec_Rel);
            pragma Assert (if Tiled then Mirrors (File, L, Bytes_Header_Size + Info_Out, Block));
            declare
               Before : constant Bytes := Block with Ghost;
            begin
               Rebind
                 (File, L, Descriptors, Pieces (I).Sec_Rel, U32 (Start), Bytes_Header_Size + Info_Out, Block);
               Agreement_Kept (File, Before, Block, 0, L.Data_Offset + Start, Tiled);
               Agreement_Kept (File, Before, Block, L.Info_At, File'Length, Tiled);
            end;
            declare
               Before : constant Bytes := Block with Ghost;
            begin
               Patch (Block, Data_At + Start, U32 (Pieces (I).Length));
               Word_Agrees (File, L.Data_Offset + Start, Before, Block, U32 (Pieces (I).Length), Tiled);
               Agreement_Extended (File, Before, Block, L.Data_Offset + Start, Container.Word_Size, Tiled);
               Agreement_Untouched
                 (File, Before, Block, L.Info_At, File'Length, L.Data_Offset + Start, Container.Word_Size, Tiled);
            end;
            Start := Start + Container.Word_Size;
         end if;
         pragma Assert
           (if Tiled
            then
              Pieces (I).Source_At = L.Data_Offset + Start
              and then Agrees (File, Block, 0, L.Data_Offset + Start)
              and then Agrees (File, Block, L.Info_At, File'Length));
         declare
            Before : constant Bytes := Block with Ghost;
         begin
            Put_Piece (File, Payloads, Deflated, Pieces (I), Block, Data_At + Start, Written);
            if not Written then
               return;
            end if;
            Agreement_Extended (File, Before, Block, L.Data_Offset + Start, Pieces (I).Length, Tiled);
            Agreement_Untouched
              (File, Before, Block, L.Info_At, File'Length, L.Data_Offset + Start, Pieces (I).Length, Tiled);
         end;
      end loop;
      Filled := Moved = Total;
      Size_Word_Kept (File, L, Sized, Block, U32 (Total), Tiled and then Filled);
   end Fill;

   procedure Tiles_Counted (File : Bytes; L : Container.Info_Layout; Pieces : Segments; Count : Offset) with
     Ghost,
     Pre  => Container.Valid_Layout (File, L) and then Tiles_Data (File, L, Pieces, Count),
     Post => Tiles_Data (File, L, Pieces (0 .. Count - 1), Count)
   is
      Part : constant Segments := Pieces (0 .. Count - 1);
   begin
      pragma Assert (for all I in 0 .. Count - 1 => Part (I) = Pieces (I));
      pragma Assert (for all I in 0 .. Count - 1 => From_File (Part (I)));
      pragma Assert (for all I in 0 .. Count - 1 => First_At (Part (I)) = First_At (Pieces (I)));
      pragma Assert (for all I in 0 .. Count - 1 => End_At (Part (I)) = End_At (Pieces (I)));
      pragma Assert (Tiles_Data (File, L, Part, Count));
   end Tiles_Counted;

   procedure Word_Carried (Part : Bytes; Whole : Bytes; At_Offset : Position) with
     Ghost,
     Pre  =>
       Fits (Part, At_Offset, Be32_Size)
       and then Fits (Whole, At_Offset, Be32_Size)
       and then Same_Bytes (Part, At_Offset, Whole, At_Offset, Be32_Size),
     Post => Word (Whole, At_Offset) = Word (Part, At_Offset)
   is
   begin
      Same_Bytes_Same_Word (Part, At_Offset, Whole, At_Offset);
      pragma Assert (U32 (Word (Whole, At_Offset)) = U32 (Word (Part, At_Offset)));
   end Word_Carried;

   procedure Write
     (File        : Bytes;
      L           : Container.Info_Layout;
      Sec_Rels    : U32_Table;
      Edits       : Edit_Table;
      Payloads    : Bytes;
      Realign     : Boolean;
      Sorted      : in out Keyed.Pairs;
      Order       : in out Keyed.Pairs;
      Edit_Plans  : in out Plans;
      Descriptors : in out Keyed.Pairs;
      Deflated    : in out Bytes;
      Pieces      : in out Segments;
      Block       : in out Bytes;
      Size        : out Offset;
      Filled      : out Boolean;
      Result      : out Tables.Status;
      Detail      : out U64)
   is
      Count : Offset;
   begin
      Size := 0;
      Filled := False;
      if Order'Length /= Edits'Length then
         Detail := Fault'Pos (Bad_Counts);
         Result := Internal_Fault;
         return;
      end if;
      Prepare (File, L, Sec_Rels, Edits, Payloads, Sorted, Order, Edit_Plans, Descriptors, Deflated, Result, Detail);
      if Result /= Ok then
         return;
      end if;
      Plan_Segments
        (File, L, Sorted, Order, Edits, Edit_Plans, Descriptors, Realign, Pieces, Count, Size, Result, Detail);
      if Result /= Ok or else Size > Block'Length then
         return;
      end if;
      if Edits'Length = 0 then
         Tiles_Counted (File, L, Pieces, Count);
      end if;
      Fill (File, L, Payloads, Deflated, Descriptors, Pieces (0 .. Count - 1), Block (0 .. Size - 1), Filled);
      if Filled and then Edits'Length = 0 then
         Word_Carried (Block (0 .. Size - 1), Block, Bytes_Header_Size + Container.Data_Size_At);
      end if;
   end Write;

end Lw.Emit;
