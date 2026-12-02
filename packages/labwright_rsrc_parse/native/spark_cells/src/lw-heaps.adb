with Lw.Octets;
with Lw.Records;

package body Lw.Heaps is

   use Lw.Records;

   Bounds_Opcode : constant := 16#2d#;
   Size_Opcode : constant := 16#1f#;
   Type_Bounds_Opcode : constant := 16#4a#;
   Doc_Bounds_Opcode : constant := 16#5f#;
   D_Bounds_Opcode : constant := 16#4c#;
   P_Bounds_Opcode : constant := 16#d6#;
   Dyn_Bounds_Opcode : constant := 16#62#;
   Rect26_Opcode : constant := 16#26#;
   Rect23_Opcode : constant := 16#23#;
   Caption_Opcode : constant := 16#22#;
   Plot_Name_Opcode : constant := 16#27#;
   Format_String_Opcode : constant := 16#74#;
   Item_Label_Opcode : constant := 16#20#;
   Symbol_Name_Opcode : constant := 16#c4#;
   Method_Name_Opcode : constant := 16#b6#;
   Description_Opcode : constant := 16#19#;
   Term_Bounds_Attribute : constant := 16#29#;
   Total_Bounds_Attribute : constant := 16#63#;
   Src_Rect_Attribute : constant := 16#64#;
   Scale_First_Attribute : constant := 16#f5#;
   Scale_Last_Attribute : constant := 16#fa#;
   Std_Num_First_Attribute : constant := 16#20#;
   Std_Num_Last_Attribute : constant := 16#22#;
   Saved_Size_Attribute : constant := 16#75#;

   Wide_Item : constant := 1 + Wide_Oid;

   subtype Depth_Count is Natural range 0 .. Max_Depth;

   type Frame_Stack is array (1 .. Max_Depth) of Offset;

   Null_Cell : constant Cell := (K => Kind'Pos (Opaque), Lead => 0, Tag => 0, A => 0, B => 0);

   function Payload_Kind (Lead : U8; Id : U8) return Kind is
     (case Lead is
        when Counted_Lead =>
          (case Id is
             when Bounds_Opcode
                | Size_Opcode
                | Type_Bounds_Opcode
                | Doc_Bounds_Opcode
                | D_Bounds_Opcode
                | P_Bounds_Opcode
                | Dyn_Bounds_Opcode
                | Rect26_Opcode
                | Rect23_Opcode
             =>
               Rect,
             when Caption_Opcode
                | Plot_Name_Opcode
                | Format_String_Opcode
                | Item_Label_Opcode
                | Symbol_Name_Opcode
                | Method_Name_Opcode
                | Description_Opcode
             =>
               Counted_Text,
             when others => Counted),
        when Counted_Plain_Lead =>
          (case Id is
             when Term_Bounds_Attribute | Total_Bounds_Attribute | Src_Rect_Attribute => Rect,
             when Scale_First_Attribute .. Scale_Last_Attribute => Real,
             when others => Counted),
        when Counted_Wide_Lead =>
          (case Id is
             when Saved_Size_Attribute => Rect,
             when Std_Num_First_Attribute .. Std_Num_Last_Attribute => Real,
             when others => Counted),
        when others => Counted);

   function Alternate_Flag (Alt : Boolean) return U16 is (if Alt then Flag_Bit (Alternate) else 0);

   function Be16 (File : Bytes; At_Offset : Offset) return U32 is
     (Shift_Left (U32 (File (At_Offset)), U8_Bits) or U32 (File (At_Offset + 1)))
   with Pre => Octets.Fits (File, At_Offset, Octets.Be16_Size);

   function Be32 (File : Bytes; At_Offset : Offset) return U32 is
     (Shift_Left (Be16 (File, At_Offset), 2 * U8_Bits) or Be16 (File, At_Offset + Octets.Be16_Size))
   with Pre => Octets.Fits (File, At_Offset, Octets.Be32_Size);

   function Opaque_Cell (Start : U32; Length : Offset) return Cell is
     ((K => Code (Opaque), Lead => 0, Tag => 0, A => Start, B => U32 (Length)))
   with Pre => Length <= U32_Last;

   procedure Bump (X : in out U64; By : U64) is
   begin
      X := (if X <= U64'Last - By then X + By else U64'Last);
   end Bump;

   procedure Append (S : in out Store; Count : in out Offset; C : Cell; Ok : in out Boolean) with
     Pre  => Count <= S'Length,
     Post => Count <= S'Length and then Count >= Count'Old and then (if Ok then Ok'Old);

   procedure Append (S : in out Store; Count : in out Offset; C : Cell; Ok : in out Boolean) is
   begin
      if Count < S'Length then
         S (Count) := C;
         Count := Count + 1;
      else
         Ok := False;
      end if;
   end Append;

   procedure Append_Bytes
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Start      : out U32;
      Ok         : in out Boolean)
   with
     Pre  => Byte_Count <= Pool'Length and then Octets.Fits (File, From, Length),
     Post => Byte_Count <= Pool'Length and then (if Ok then Ok'Old and then Length <= U32_Last);

   procedure Append_Bytes
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Start      : out U32;
      Ok         : in out Boolean)
   is
   begin
      Start := 0;
      if Length > Pool'Length - Byte_Count or else Byte_Count > U32_Last or else Length > U32_Last then
         Ok := False;
         return;
      end if;
      Start := U32 (Byte_Count);
      if Length > 0 then
         Pool (Byte_Count .. Byte_Count + Length - 1) := File (From .. From + Length - 1);
      end if;
      Byte_Count := Byte_Count + Length;
   end Append_Bytes;

   procedure Scalar_Record
     (File  : Bytes;
      P     : Offset;
      Last  : Offset;
      W     : Offset;
      C     : out Cell;
      Len   : out Offset;
      Found : out Boolean)
   with
     Pre  => P <= Last and then Last <= File'Length and then W in 0 .. Marker_Width,
     Post => (if Found then Len in 1 .. Last - P);

   procedure Scalar_Record
     (File  : Bytes;
      P     : Offset;
      Last  : Offset;
      W     : Offset;
      C     : out Cell;
      Len   : out Offset;
      Found : out Boolean)
   is
      V : U64 := 0;
   begin
      C := Null_Cell;
      Len := 0;
      Found := False;
      if Last - P < Pair_Length + W then
         return;
      end if;
      for T in 0 .. W - 1 loop
         V := Shift_Left (V, U8_Bits) or U64 (File (P + Pair_Length + T));
      end loop;
      C :=
        (K    => Code (Scalar),
         Lead => File (P),
         Tag  => U16 (File (P + 1)),
         A    => U32'Mod (V),
         B    => U32'Mod (Shift_Right (V, 4 * U8_Bits)));
      Len := Pair_Length + W;
      Found := True;
   end Scalar_Record;

   procedure Counted_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      Escapable  : Boolean;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   with
     Pre  => P <= Last and then Last <= File'Length and then Byte_Count <= Pool'Length,
     Post => Byte_Count <= Pool'Length and then (if Found then Len in 1 .. Last - P) and then (if Ok then Ok'Old);

   procedure Counted_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      Escapable  : Boolean;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   is
      Head : Offset := Counted_Head;
      Length : Offset;
      Alt : Boolean := False;
      Lead : U8;
      Id : U8;
      K : Kind;
      Tag : U16;
      Start : U32;
   begin
      C := Null_Cell;
      Len := 0;
      Found := False;
      if Last - P < Counted_Head then
         return;
      end if;
      Length := Offset (File (P + Count_At));
      if Escapable and then Length = Escaped_Length then
         if Last - P < Escaped_Head then
            return;
         end if;
         Head := Escaped_Head;
         Length := Offset (Be16 (File, P + Counted_Head));
         Alt := Length < Escaped_Length;
      end if;
      if Last - P - Head < Length then
         return;
      end if;
      Lead := File (P);
      Id := File (P + 1);
      K := Payload_Kind (Lead, Id);
      Tag := Make_Tag (Id, Alternate_Flag (Alt), One);
      if K in Rect | Real and then Length = Rect_Length then
         C :=
           (K    => Code (K),
            Lead => Lead,
            Tag  => Tag,
            A    => Be32 (File, P + Head),
            B    => Be32 (File, P + Head + Rect_Half));
      else
         Append_Bytes (File, P + Head, Length, Pool, Byte_Count, Start, Ok);
         if not Ok then
            return;
         end if;
         C :=
           (K    => Code (if K = Counted_Text then Counted_Text else Counted),
            Lead => Lead,
            Tag  => Tag,
            A    => Start,
            B    => U32 (Length));
      end if;
      Len := Head + Length;
      Found := True;
   end Counted_Record;

   procedure Oid_At
     (File      : Bytes;
      At_Offset : Offset;
      Last      : Offset;
      V         : out U32;
      Alt       : out Boolean;
      Len       : out Offset;
      Found     : out Boolean)
   with
     Pre  => At_Offset <= Last and then Last <= File'Length,
     Post => (if Found then Len in 1 .. Last - At_Offset);

   procedure Oid_At
     (File      : Bytes;
      At_Offset : Offset;
      Last      : Offset;
      V         : out U32;
      Alt       : out Boolean;
      Len       : out Offset;
      Found     : out Boolean)
   is
   begin
      V := 0;
      Alt := False;
      Len := 0;
      Found := False;
      if Last - At_Offset < Narrow_Oid then
         return;
      end if;
      if (File (At_Offset) and Wide_Bit) = 0 then
         V := Be16 (File, At_Offset);
         Len := Narrow_Oid;
         Found := True;
         return;
      end if;
      if Last - At_Offset < Wide_Oid then
         return;
      end if;
      V := Be32 (File, At_Offset + Wide_Value_At);
      Alt := V < Narrow_Limit;
      Len := Wide_Oid;
      Found := True;
   end Oid_At;

   procedure Item_At
     (File  : Bytes;
      Pos   : Offset;
      Last  : Offset;
      V     : out U32;
      Alt   : out Boolean;
      Step  : out Offset;
      Found : out Boolean)
   with
     Pre  => Pos <= Last and then Last <= File'Length,
     Post => (if Found then Step in 1 .. Last - Pos and then Pos < Last);

   procedure Item_At
     (File  : Bytes;
      Pos   : Offset;
      Last  : Offset;
      V     : out U32;
      Alt   : out Boolean;
      Step  : out Offset;
      Found : out Boolean)
   is
      Wide : Boolean;
   begin
      V := 0;
      Alt := False;
      Step := 0;
      Found := False;
      if Last - Pos < Long_Element then
         return;
      end if;
      Wide := File (Pos) = Oid_Tag and then (File (Pos + 1) and Wide_Bit) /= 0;
      if not Wide then
         V := Be16 (File, Pos + 1);
         Step := Long_Element;
         Found := True;
         return;
      end if;
      if Last - Pos < Wide_Item then
         return;
      end if;
      V := Be32 (File, Pos + 1 + Wide_Value_At);
      Alt := V < Narrow_Limit;
      Step := Wide_Item;
      Found := True;
   end Item_At;

   procedure Scan_Items
     (File      : Bytes;
      P         : Offset;
      Last      : Offset;
      N         : Offset;
      Uniform   : out Boolean;
      Oid_Items : out Boolean;
      Len       : out Offset;
      Found     : out Boolean)
   with
     Pre  => P <= Last and then Last <= File'Length and then Last - P >= List_Head and then N <= Max_Count,
     Post => (if Found then Len in List_Tag_At .. Last - P);

   procedure Scan_Items
     (File      : Bytes;
      P         : Offset;
      Last      : Offset;
      N         : Offset;
      Uniform   : out Boolean;
      Oid_Items : out Boolean;
      Len       : out Offset;
      Found     : out Boolean)
   is
      Pos : Offset := P + List_Tag_At;
      First_Lead : constant U8 := (if N = 0 then Long_Tag else File (P + List_Tag_At));
      V : U32;
      Alt : Boolean;
      Step : Offset;
   begin
      Uniform := True;
      Oid_Items := First_Lead = Oid_Tag;
      Len := 0;
      for Index in 1 .. N loop
         Item_At (File, Pos, Last, V, Alt, Step, Found);
         if not Found then
            return;
         end if;
         if Alt
           or else V > Max_Class
           or else File (Pos) /= First_Lead
           or else (First_Lead = Oid_Tag and then V >= Narrow_Limit)
         then
            Uniform := False;
         end if;
         Pos := Pos + Step;
         pragma Loop_Invariant (Pos in P + List_Tag_At .. Last);
      end loop;
      Uniform := Uniform and then First_Lead in Long_Tag | Oid_Tag;
      Len := Pos - P;
      Found := True;
   end Scan_Items;

   procedure Words_Cell
     (File       : Bytes;
      P          : Offset;
      N          : Offset;
      Short      : Boolean;
      Oid_Items  : Boolean;
      Len        : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Ok         : in out Boolean)
   with
     Pre  =>
       Octets.Fits (File, P, Len)
       and then Len >= List_Tag_At
       and then N <= Max_Count
       and then Byte_Count <= Pool'Length,
     Post => Byte_Count <= Pool'Length and then (if Ok then Ok'Old);

   procedure Words_Cell
     (File       : Bytes;
      P          : Offset;
      N          : Offset;
      Short      : Boolean;
      Oid_Items  : Boolean;
      Len        : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Ok         : in out Boolean)
   is
      Start : U32;
      Flags : constant U16 :=
        (if Short then Flag_Bit (Lw.Records.Short) else 0) or (if Oid_Items then Flag_Bit (Lw.Records.Oid_Items) else 0);
   begin
      C := Null_Cell;
      if Short then
         if Len /= List_Head + Element_Size * N then
            Ok := False;
            return;
         end if;
         Append_Bytes (File, P + List_Head, Element_Size * N, Pool, Byte_Count, Start, Ok);
      else
         if Len /= List_Tag_At + Long_Element * N
           or else Element_Size * N > Pool'Length - Byte_Count
           or else Byte_Count > U32_Last
         then
            Ok := False;
            return;
         end if;
         Start := U32 (Byte_Count);
         for Index in 0 .. N - 1 loop
            Pool (Byte_Count + Element_Size * Index) := File (P + List_Tag_At + Long_Element * Index + 1);
            Pool (Byte_Count + Element_Size * Index + 1) := File (P + List_Tag_At + Long_Element * Index + 2);
         end loop;
         Byte_Count := Byte_Count + Element_Size * N;
      end if;
      if not Ok then
         return;
      end if;
      C :=
        (K    => Code (Lw.Cells.Words),
         Lead => File (P),
         Tag  => Make_Tag (File (P + 1), Flags, Two),
         A    => Start,
         B    => U32 (Element_Size * N));
   end Words_Cell;

   procedure Item_Cells
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      N          : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      C          : out Cell;
      Ok         : in out Boolean)
   with
     Pre  =>
       P <= Last
       and then Last <= File'Length
       and then Last - P >= List_Head
       and then N <= Max_Count
       and then Cell_Count <= S'Length,
     Post => Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Old and then (if Ok then Ok'Old);

   procedure Item_Cells
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      N          : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      C          : out Cell;
      Ok         : in out Boolean)
   is
      Base : constant Offset := Cell_Count;
      Pos : Offset := P + List_Tag_At;
      V : U32;
      Alt : Boolean;
      Step : Offset;
      Found : Boolean;
   begin
      C := Null_Cell;
      if Base > U32_Last then
         Ok := False;
         return;
      end if;
      for Index in 1 .. N loop
         Item_At (File, Pos, Last, V, Alt, Step, Found);
         if not Found then
            Ok := False;
            return;
         end if;
         Append
           (S, Cell_Count, (K => Code (Item), Lead => File (Pos), Tag => Alternate_Flag (Alt), A => V, B => 0), Ok);
         Pos := Pos + Step;
         pragma Loop_Invariant (Pos in P + List_Tag_At .. Last);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Loop_Entry);
         pragma Loop_Invariant (if Ok then Ok'Loop_Entry);
      end loop;
      C := (K => Code (Typed_List), Lead => File (P), Tag => Make_Tag (File (P + 1), 0, One), A => U32 (Base), B => U32 (N));
   end Item_Cells;

   procedure Typed_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   with
     Pre  =>
       P <= Last
       and then Last <= File'Length
       and then Last - P >= List_Head
       and then Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then Byte_Count <= Pool'Length
       and then (if Found then Len in 1 .. Last - P)
       and then (if Ok then Ok'Old);

   procedure Typed_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   is
      Lead : constant U8 := File (P);
      Id : constant U8 := File (P + 1);
      N : constant Offset := Offset (File (P + Count_At));
      First_Tag : constant U8 := File (P + List_Tag_At);
      V : U32;
      Alt : Boolean;
      Oid_Len : Offset;
      Uniform : Boolean;
      Oid_Items : Boolean;
   begin
      C := Null_Cell;
      Len := 0;
      if N = Ref_Items and then First_Tag = Oid_Tag then
         Oid_At (File, P + List_Head, Last, V, Alt, Oid_Len, Found);
         if Found then
            C := (K => Code (Ref), Lead => Lead, Tag => Make_Tag (Id, Alternate_Flag (Alt), One), A => V, B => 0);
            Len := List_Head + Oid_Len;
         end if;
         return;
      end if;
      if N = Open_Items
        and then First_Tag = Long_Tag
        and then Last - P - List_Head >= Long_Element
        and then File (P + List_Head + Class_Size) = Oid_Tag
      then
         Oid_At (File, P + Open_Oid_At, Last, V, Alt, Oid_Len, Found);
         if Found then
            C :=
              (K    => Code (Open),
               Lead => Lead,
               Tag  => Make_Tag (Id, Alternate_Flag (Alt), One),
               A    => Be16 (File, P + List_Head),
               B    => V);
            Len := Open_Oid_At + Oid_Len;
         end if;
         return;
      end if;
      if First_Tag = Short_Tag then
         Found := Last - P - List_Head >= Element_Size * N;
         if Found then
            Len := List_Head + Element_Size * N;
            Words_Cell (File, P, N, True, False, Len, Pool, Byte_Count, C, Ok);
         end if;
         return;
      end if;
      Scan_Items (File, P, Last, N, Uniform, Oid_Items, Len, Found);
      if not Found then
         return;
      end if;
      if Uniform then
         Words_Cell (File, P, N, False, Oid_Items, Len, Pool, Byte_Count, C, Ok);
      else
         Item_Cells (File, P, Last, N, S, Cell_Count, C, Ok);
      end if;
   end Typed_Record;

   procedure Decode_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   with
     Pre  => P <= Last and then Last <= File'Length and then Cell_Count <= S'Length and then Byte_Count <= Pool'Length,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then Byte_Count <= Pool'Length
       and then (if Found then Len in 1 .. Last - P)
       and then (if Ok then Ok'Old);

   procedure Decode_Record
     (File       : Bytes;
      P          : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      C          : out Cell;
      Len        : out Offset;
      Found      : out Boolean;
      Ok         : in out Boolean)
   is
      Listed : Boolean;
   begin
      C := Null_Cell;
      Len := 0;
      Found := False;
      if Last - P < Pair_Length then
         return;
      end if;
      Listed := Last - P >= List_Head and then File (P + List_Tag_At) in Short_Tag | Oid_Tag | Long_Tag;
      case Shape_Of (File (P)) is
         when Attribute | Fixed_Pair =>
            Scalar_Record (File, P, Last, Width_Of (File (P)), C, Len, Found);
         when Escaped_Counted =>
            Counted_Record (File, P, Last, True, Pool, Byte_Count, C, Len, Found, Ok);
         when Plain_Counted =>
            Counted_Record (File, P, Last, False, Pool, Byte_Count, C, Len, Found, Ok);
         when Reference =>
            if Listed and then File (P + Count_At) = Ref_Items and then File (P + List_Tag_At) /= Short_Tag then
               Typed_Record (File, P, Last, S, Cell_Count, Pool, Byte_Count, C, Len, Found, Ok);
            end if;
         when Marker =>
            if File (P + 1) = Marker_Id then
               Scalar_Record (File, P, Last, Marker_Width, C, Len, Found);
            end if;
         when Pair_Or_List =>
            if Listed then
               Typed_Record (File, P, Last, S, Cell_Count, Pool, Byte_Count, C, Len, Found, Ok);
            else
               Scalar_Record (File, P, Last, 0, C, Len, Found);
            end if;
         when Unframed =>
            null;
      end case;
   end Decode_Record;

   function Leaf_Reproduces (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean is
     (if Kind_Of (C) in Record_Kind then Record_Matches (C, Pool, File, P, Len)
      else
        Leaf_Sound (C, Pool)
        and then not Is_Run (C)
        and then Leaf_Size (C) = Len
        and then (for all T in 0 .. Len - 1 => Leaf_Byte (C, Pool, T) = File (P + T)))
   with
     Pre  => Octets.Fits (File, P, Len),
     Post =>
       Leaf_Reproduces'Result
       = (Leaf_Sound (C, Pool)
          and then not Is_Run (C)
          and then Leaf_Size (C) = Len
          and then (for all T in 0 .. Len - 1 => Leaf_Byte (C, Pool, T) = File (P + T)));

   function Typed_Reproduces
     (C : Cell; S : Store; Cell_Count : Offset; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean
   with Pre => Cell_Count <= S'Length and then Octets.Fits (File, P, Len);

   function Typed_Reproduces
     (C : Cell; S : Store; Cell_Count : Offset; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean
   is
      Q : Offset := Typed_Head;
      Item_Cell : Cell;
      Item_Size : Offset;
   begin
      if not Leaf_Sound (C, Pool)
        or else Len < Typed_Head
        or else First (C) > Cell_Count
        or else Count (C) > Cell_Count - First (C)
      then
         return False;
      end if;
      for T in Offset range 0 .. Typed_Head - 1 loop
         if Typed_Head_Byte (C, T) /= File (P + T) then
            return False;
         end if;
      end loop;
      for K in 0 .. Count (C) - 1 loop
         Item_Cell := S (First (C) + K);
         Item_Size := Leaf_Size (Item_Cell);
         if Kind_Of (Item_Cell) /= Item
           or else Item_Size > Len - Q
           or else not Leaf_Reproduces (Item_Cell, Pool, File, P + Q, Item_Size)
         then
            return False;
         end if;
         Q := Q + Item_Size;
         pragma Loop_Invariant (Q <= Len);
      end loop;
      return Q = Len;
   end Typed_Reproduces;

   function Reproduces
     (C : Cell; S : Store; Cell_Count : Offset; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean
   is (if Kind_Of (C) = Typed_List then Typed_Reproduces (C, S, Cell_Count, Pool, File, P, Len)
       else Leaf_Reproduces (C, Pool, File, P, Len))
   with Pre => Cell_Count <= S'Length and then Octets.Fits (File, P, Len);

   procedure Push_Kid (Kids : in out Store; Top : in out Offset; C : Cell; Ok : in out Boolean) with
     Pre  => Top <= Kids'Length,
     Post => Top <= Kids'Length and then (if Ok then Ok'Old);

   procedure Push_Kid (Kids : in out Store; Top : in out Offset; C : Cell; Ok : in out Boolean) is
   begin
      if Top < Kids'Length then
         Kids (Top) := C;
         Top := Top + 1;
      else
         Ok := False;
      end if;
   end Push_Kid;

   procedure Copy_Run
     (Kids       : Store;
      From       : Offset;
      Top        : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Base       : out Offset;
      Ok         : in out Boolean)
   with
     Pre  => Top <= Kids'Length and then Cell_Count <= S'Length,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then (if Ok then Ok'Old and then From <= Top and then Base <= U32_Last and then Top - From <= U32_Last);

   procedure Copy_Run
     (Kids       : Store;
      From       : Offset;
      Top        : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Base       : out Offset;
      Ok         : in out Boolean)
   is
   begin
      Base := Cell_Count;
      if From > Top or else Top - From > S'Length - Cell_Count or else Cell_Count > U32_Last or else Top - From > U32_Last
      then
         Ok := False;
         return;
      end if;
      if Top > From then
         S (Cell_Count .. Cell_Count + (Top - From) - 1) := Kids (From .. Top - 1);
      end if;
      Cell_Count := Cell_Count + (Top - From);
   end Copy_Run;

   procedure Close_Frame
     (Kids       : in out Store;
      Top        : in out Offset;
      Start      : Offset;
      Lead       : U8;
      Tag        : U16;
      S          : in out Store;
      Cell_Count : in out Offset;
      Ok         : in out Boolean)
   with
     Pre  => Top <= Kids'Length and then Cell_Count <= S'Length,
     Post =>
       Top <= Kids'Length and then Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Old and then (if Ok then Ok'Old);

   procedure Close_Frame
     (Kids       : in out Store;
      Top        : in out Offset;
      Start      : Offset;
      Lead       : U8;
      Tag        : U16;
      S          : in out Store;
      Cell_Count : in out Offset;
      Ok         : in out Boolean)
   is
      Base : Offset;
   begin
      if Start >= Top then
         Ok := False;
         return;
      end if;
      Copy_Run (Kids, Start, Top, S, Cell_Count, Base, Ok);
      if not Ok then
         return;
      end if;
      Kids (Start) := (K => Code (Nest), Lead => Lead, Tag => Tag, A => U32 (Base), B => U32 (Top - Start));
      Top := Start + 1;
   end Close_Frame;

   procedure Place
     (C          : Cell;
      Kids       : in out Store;
      Top        : in out Offset;
      Frames     : in out Frame_Stack;
      Depth      : in out Depth_Count;
      S          : in out Store;
      Cell_Count : in out Offset;
      Nested     : in out Boolean;
      Ok         : in out Boolean)
   with
     Pre  => Top <= Kids'Length and then Cell_Count <= S'Length,
     Post =>
       Top <= Kids'Length
       and then Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then (if Ok then Ok'Old);

   procedure Place
     (C          : Cell;
      Kids       : in out Store;
      Top        : in out Offset;
      Frames     : in out Frame_Stack;
      Depth      : in out Depth_Count;
      S          : in out Store;
      Cell_Count : in out Offset;
      Nested     : in out Boolean;
      Ok         : in out Boolean)
   is
      Framed : constant Boolean := Kind_Of (C) /= Opaque;
   begin
      if Framed and then Is_Open (C.Lead) and then Kind_Of (C) not in Scalar | Counted then
         if Depth = Max_Depth then
            Nested := False;
            return;
         end if;
         Depth := Depth + 1;
         Frames (Depth) := Top;
         Push_Kid (Kids, Top, C, Ok);
      elsif Framed and then Is_Close (C.Lead) then
         if Depth = 0 or else Kind_Of (C) /= Scalar or else Width_Of (C.Lead) /= 0 then
            Nested := False;
            return;
         end if;
         Close_Frame (Kids, Top, Frames (Depth), C.Lead, C.Tag, S, Cell_Count, Ok);
         Depth := Depth - 1;
      else
         Push_Kid (Kids, Top, C, Ok);
      end if;
   end Place;

   procedure Frame_Records
     (File       : Bytes;
      From       : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Kids       : in out Store;
      Top        : in out Offset;
      Counts     : in out Tally;
      Gate       : Boolean;
      Nested     : out Boolean;
      Ok         : in out Boolean)
   with
     Pre  =>
       From <= Last
       and then Last <= File'Length
       and then Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then Top <= Kids'Length,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then Byte_Count <= Pool'Length
       and then Top <= Kids'Length
       and then (if Ok then Ok'Old);

   procedure Frame_Records
     (File       : Bytes;
      From       : Offset;
      Last       : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Kids       : in out Store;
      Top        : in out Offset;
      Counts     : in out Tally;
      Gate       : Boolean;
      Nested     : out Boolean;
      Ok         : in out Boolean)
   is
      Frames : Frame_Stack := [others => 0];
      Depth : Depth_Count := 0;
      P : Offset := From;
      C : Cell;
      Len : Offset;
      Found : Boolean;
      Mark_Cells : Offset;
      Mark_Bytes : Offset;
      Start : U32;
   begin
      Nested := True;
      while P < Last loop
         Mark_Cells := Cell_Count;
         Mark_Bytes := Byte_Count;
         Decode_Record (File, P, Last, S, Cell_Count, Pool, Byte_Count, C, Len, Found, Ok);
         exit when not Ok or else not Found;
         Bump (Counts.Records, 1);
         if Gate and then not Reproduces (C, S, Cell_Count, Pool, File, P, Len) then
            Cell_Count := Mark_Cells;
            Byte_Count := Mark_Bytes;
            Append_Bytes (File, P, Len, Pool, Byte_Count, Start, Ok);
            exit when not Ok;
            C := Opaque_Cell (Start, Len);
            Bump (Counts.Fallbacks, 1);
         end if;
         P := P + Len;
         Place (C, Kids, Top, Frames, Depth, S, Cell_Count, Nested, Ok);
         exit when not Ok or else not Nested;
         Counts.Deepest := U64'Max (Counts.Deepest, U64 (Depth));
         pragma Loop_Invariant (P in From .. Last);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Loop_Entry);
         pragma Loop_Invariant (Byte_Count <= Pool'Length and then Top <= Kids'Length);
         pragma Loop_Invariant (Ok and then Nested);
         pragma Loop_Variant (Increases => P);
      end loop;
      if not Ok or else not Nested then
         return;
      end if;
      while Depth > 0 loop
         Close_Frame (Kids, Top, Frames (Depth), 0, 0, S, Cell_Count, Ok);
         exit when not Ok;
         Depth := Depth - 1;
         pragma Loop_Invariant (Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Loop_Entry);
         pragma Loop_Invariant (Top <= Kids'Length);
         pragma Loop_Invariant (Ok);
         pragma Loop_Variant (Decreases => Depth);
      end loop;
      if not Ok or else P >= Last then
         return;
      end if;
      Append_Bytes (File, P, Last - P, Pool, Byte_Count, Start, Ok);
      if not Ok then
         return;
      end if;
      Push_Kid (Kids, Top, Opaque_Cell (Start, Last - P), Ok);
      Bump (Counts.Tails, 1);
      Bump (Counts.Tail_Bytes, U64 (Last - P));
   end Frame_Records;

   procedure Decode_Body
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      S          : in out Store;
      Cell_Count : in out Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Kids       : in out Store;
      Content    : out Cell;
      Counts     : in out Tally;
      Gate       : Boolean;
      Ok         : in out Boolean)
   is
      Mark_Cells : constant Offset := Cell_Count;
      Mark_Bytes : constant Offset := Byte_Count;
      Stored_Word : U32;
      Stored : Boolean;
      Top : Offset := 0;
      Nested : Boolean;
      Base : Offset;
      Start : U32;
   begin
      Content := Null_Cell;
      Bump (Counts.Heaps, 1);
      if Length >= Length_Word then
         Stored_Word := Be32 (File, From);
         Stored := Offset (Stored_Word) /= Length - Length_Word;
         if Stored then
            Push_Kid (Kids, Top, (K => Code (Int), Lead => Word'Pos (Be32_Word), Tag => 0, A => Stored_Word, B => 0), Ok);
            Bump (Counts.Stored_Lengths, 1);
         end if;
         Frame_Records
           (File, From + Length_Word, From + Length, S, Cell_Count, Pool, Byte_Count, Kids, Top, Counts, Gate, Nested, Ok);
         if not Ok then
            return;
         end if;
         if Nested then
            Copy_Run (Kids, 0, Top, S, Cell_Count, Base, Ok);
            if Ok then
               Content :=
                 (K    => Code (Heap),
                  Lead => (if Stored then Stored_Length_Flag else 0),
                  Tag  => 0,
                  A    => U32 (Base),
                  B    => U32 (Top));
               Bump (Counts.Nested, 1);
            end if;
            return;
         end if;
         Cell_Count := Mark_Cells;
         Byte_Count := Mark_Bytes;
      end if;
      Append_Bytes (File, From, Length, Pool, Byte_Count, Start, Ok);
      if Ok then
         Content := Opaque_Cell (Start, Length);
      end if;
      Bump (Counts.Opaque_Bodies, 1);
   end Decode_Body;

end Lw.Heaps;
