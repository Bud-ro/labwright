with Lw.Envelope;
with Lw.Octets;
with Lw.Zlib;

package body Lw.Emit is

   use Lw.Octets;
   use Lw.Tables;

   Max_Target_At : constant := 2 ** 34;
   Max_Deflate_Capacity : constant := 2 ** 60;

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
         Result := Out_Of_Memory;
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
               Result := Out_Of_Memory;
               return;
            end if;
            Capacity := Capacity - Envelope.Stream_At;
            Zlib.Deflate (Payloads, Taken, Length, Deflated, Used + Envelope.Stream_At, Capacity, Produced);
            if Produced < 0 or else Produced > Capacity then
               Result := Out_Of_Memory;
               return;
            end if;
            Put_Be32 (Deflated, Used, Edits (I).Len);
            Edit_Plans (I) :=
              (Source_At => U64 (Used), Length => U64 (Envelope.Stream_At + Produced), Flags => Plan_Deflated);
            Used := Used + Envelope.Stream_At + Produced;
         else
            Edit_Plans (I) := (Source_At => U64 (Taken), Length => U64 (Length), Flags => 0);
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

   function Carries_Section (Piece : Segment) return Boolean is (Piece.Kind >= Segment_Stored);

   procedure Advance (Position : in out Offset; Piece : Segment; Fits : out Boolean) with
     Pre  => Position <= Max_File_Bytes,
     Post =>
       Position <= Max_File_Bytes
       and then Position >= Position'Old
       and then
         (if Fits
          then
            Piece.Length <= Max_File_Bytes
            and then
              Position
              = Position'Old + Offset (Piece.Length) + (if Carries_Section (Piece) then Container.Word_Size else 0)
          else Position = Position'Old)
   is
      Step : Offset;
   begin
      Fits := False;
      if Piece.Length > Max_File_Bytes then
         return;
      end if;
      Step := Offset (Piece.Length) + (if Carries_Section (Piece) then Container.Word_Size else 0);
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
     Post => Steady (State, Pieces)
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

   function Described (Descriptors : Keyed.Pairs; Key : U32) return Boolean is
      Found : constant Offset := Keyed.Lower_Bound (Descriptors, Key);
   begin
      return Found < Descriptors'Length and then Descriptors (Found).Key = Key;
   end Described;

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
      Data_At       : constant Offset := L.Data_Offset;
      Data_Size     : constant Offset := L.Info_At - L.Data_Offset;
      Final_Sec_Rel : constant Optional_Offset := Container.Final_Entry_Sec_Rel (File, L);
      State         : Cursor := (Position => 0, Count => 0, Overflow => False);
      Read          : Offset := 0;
      Shifted       : Boolean := False;
      Have_Previous : Boolean := False;
      Previous      : U32 := 0;
      Key           : U32;
      Sec_Rel       : Offset;
      Stored        : Offset;
      Piece         : Segment;
      Found         : Offset;
      Chosen        : Offset;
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
         Key := Sorted (I).Key;
         Sec_Rel := Offset (Key);
         if not (Have_Previous and then Previous = Key) then
            Have_Previous := True;
            Previous := Key;
            if Sec_Rel >= Read and then Sec_Rel <= Data_Size - Container.Word_Size then
               Stored := Word (File, Data_At + Sec_Rel);
               if Read < Sec_Rel and then not (Shifted and then Realign) then
                  Append
                    (Pieces,
                     State,
                     (Source_At => U64 (Data_At + Read), Length => U64 (Sec_Rel - Read), Sec_Rel => 0, Kind => Segment_Gap));
               end if;
               if Stored > Data_Size - Container.Word_Size - Sec_Rel then
                  Read := Sec_Rel;
                  exit;
               end if;
               if Shifted and then Realign and then State.Position mod Alignment /= 0 then
                  Append
                    (Pieces,
                     State,
                     (Source_At => 0,
                      Length    => U64 (Alignment - State.Position mod Alignment),
                      Sec_Rel   => 0,
                      Kind      => Segment_Padding));
               end if;
               Piece :=
                 (Source_At => U64 (Data_At + Sec_Rel + Container.Word_Size),
                  Length    => U64 (Stored),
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
                       (if (Edit_Plans (Chosen).Flags and Plan_Deflated) /= 0
                        then Segment_Deflated
                        else Segment_Payload);
                  end if;
               end if;
               if Piece.Length /= U64 (Stored) then
                  Shifted := True;
               end if;
               Append (Pieces, State, Piece);
               Read := Sec_Rel + Container.Word_Size + Stored;
            end if;
         end if;
      end loop;
      if Read < Data_Size and then not (Shifted and then Realign) then
         Append
           (Pieces,
            State,
            (Source_At => U64 (Data_At + Read), Length => U64 (Data_Size - Read), Sec_Rel => 0, Kind => Segment_Gap));
      end if;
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

   procedure Patch (Target : in out Bytes; At_Offset : Offset; Value : U32) is
   begin
      if Fits (Target, At_Offset, Be32_Size) then
         Put_Be32 (Target, At_Offset, Value);
      end if;
   end Patch;

   procedure Rebind
     (File        : Bytes;
      L           : Container.Info_Layout;
      Descriptors : Keyed.Pairs;
      Key         : U32;
      Moved       : U32;
      Info_Out_At : Offset;
      Block       : in out Bytes)
   with
     Pre => Container.Valid_Layout (File, L) and then Info_Out_At <= Max_Target_At
   is
      Described     : Offset := Keyed.Lower_Bound (Descriptors, Key);
      Descriptor_At : Offset;
   begin
      while Described < Descriptors'Length and then Descriptors (Described).Key = Key loop
         pragma Loop_Variant (Increases => Described);
         Descriptor_At := Offset (Descriptors (Described).Value);
         if Descriptor_At <= L.Info_Length - Container.Descriptor_Size
           and then
             Be32 (File, L.Info_At + Descriptor_At + Container.Descriptor_Space_At) = Container.Own_Space_Word
         then
            Patch (Block, Info_Out_At + Descriptor_At + Container.Descriptor_Sec_Rel_At, Moved);
         end if;
         Described := Described + 1;
      end loop;
      if Container.Final_Entry_Sec_Rel (File, L) = Offset (Key) then
         Patch (Block, Info_Out_At + L.Name_Table_At + Container.Name_Table_Sec_Rel_At, Moved);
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
     Pre => At_Offset <= Max_Target_At and then Piece.Length <= Max_File_Bytes
   is
      Length : constant Offset := Offset (Piece.Length);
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
      if Piece.Source_At > Max_Offset then
         return;
      end if;
      From := Offset (Piece.Source_At);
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
      Total    : Offset := 0;
      Moved    : Offset := 0;
      Start    : Offset;
      Info_Out : Offset;
      Fits     : Boolean;
      Written  : Boolean;
   begin
      Filled := False;
      for I in Pieces'Range loop
         pragma Loop_Invariant (Total <= Max_File_Bytes);
         Advance (Total, Pieces (I), Fits);
         if not Fits then
            return;
         end if;
      end loop;
      if L.Data_Offset + Total + L.Info_Length > Max_File_Bytes
        or else Block'Length /= Bytes_Header_Size + L.Data_Offset + Total + L.Info_Length
      then
         return;
      end if;
      Info_Out := L.Data_Offset + Total;
      Put_Host_U64 (Block, 0, U64 (Block'Length));
      Copy (File, 0, Block, Bytes_Header_Size, L.Data_Offset);
      Put_Be32 (Block, Bytes_Header_Size + Container.Info_Offset_At, U32 (Info_Out));
      Put_Be32 (Block, Bytes_Header_Size + Container.Data_Size_At, U32 (Total));
      Copy (File, L.Info_At, Block, Bytes_Header_Size + Info_Out, L.Info_Length);
      for I in Pieces'Range loop
         pragma Loop_Invariant (Moved <= Max_File_Bytes);
         Start := Moved;
         Advance (Moved, Pieces (I), Fits);
         if not Fits then
            return;
         end if;
         if Carries_Section (Pieces (I)) then
            Rebind
              (File, L, Descriptors, Pieces (I).Sec_Rel, U32 (Start), Bytes_Header_Size + Info_Out, Block);
            Patch (Block, Data_At + Start, U32 (Pieces (I).Length));
            Start := Start + Container.Word_Size;
         end if;
         Put_Piece (File, Payloads, Deflated, Pieces (I), Block, Data_At + Start, Written);
         if not Written then
            return;
         end if;
      end loop;
      Filled := Moved = Total;
   end Fill;

end Lw.Emit;
