with Lw.Octets; use Lw.Octets;

package Lw.Heap_Format with
  Pure,
  Always_Terminates
is

   Length_Word : constant := 4;

   Marker : constant U8 := 16#02#;
   Number_Fixed : constant U8 := 16#04#;
   Close_First : constant U8 := 16#08#;
   Close_Fixed_Last : constant U8 := 16#09#;
   Close_Last : constant U8 := 16#0b#;
   Open_First : constant U8 := 16#10#;
   Open_Last : constant U8 := 16#13#;
   Reference_Strict : constant U8 := 16#14#;
   Reference_First : constant U8 := 16#14#;
   Reference_Last : constant U8 := 16#17#;
   Plain_Last : constant U8 := 16#1f#;
   Counted_Opcode : constant U8 := 16#c4#;
   Counted_High : constant U8 := 16#c#;
   Page_Mask : constant U8 := 16#03#;
   Attribute_Low_First : constant U8 := 16#4#;
   Attribute_Low_Last : constant U8 := 16#6#;
   Nibble_Modulus : constant := 16;

   Short_Tag : constant U8 := 16#fb#;
   Oid_Tag : constant U8 := 16#fd#;
   Number_Tag : constant U8 := 16#fe#;
   Number_Fa_Tag : constant U8 := 16#fa#;
   Void_Oid_Tag : constant U8 := 16#f8#;

   type Stream_Encoding is (C4_Encoding, C_Encoding);

   type Nibble is mod 16;

   Clear_Nibble : constant Nibble := 16#0#;
   One_Nibble : constant Nibble := 16#2#;
   Two_Nibble : constant Nibble := 16#4#;
   Three_Nibble : constant Nibble := 16#6#;
   Four_Nibble : constant Nibble := 16#8#;
   Set_Nibble : constant Nibble := 16#e#;

   Max_Number_Width : constant := 4;

   function Known_Width (N : Nibble) return Boolean is
     (N in Clear_Nibble | One_Nibble | Two_Nibble | Three_Nibble | Four_Nibble | Set_Nibble);

   function Width_Of (N : Nibble) return Big is
     (case N is
        when One_Nibble => 1,
        when Two_Nibble => 2,
        when Three_Nibble => 3,
        when Four_Nibble => 4,
        when others => 0)
   with Post => Width_Of'Result in 0 .. Max_Number_Width;

   function Nibble_Of_Width (Width : U32; Flag_Set : Boolean) return Nibble is
     (case Width is
        when 0 => (if Flag_Set then Set_Nibble else Clear_Nibble),
        when 1 => One_Nibble,
        when 2 => Two_Nibble,
        when 3 => Three_Nibble,
        when others => Four_Nibble);

   Page_Shift : constant := 256;
   Max_Id : constant U16 := 16#3ff#;
   Max_Number_Page : constant U8 := 2;
   Pair_Len : constant := 2;
   Counted_Head : constant := 3;
   Wide_Bit : constant U8 := 16#80#;
   Wide_Escape_First : constant U8 := 16#80#;
   Wide_Escape_Second : constant U8 := 16#00#;
   Wide_Escape_Len : constant := 2;
   Narrow_Limit : constant := 16#8000#;
   Narrow_Oid_Len : constant := 2;
   Wide_Oid_Len : constant := Wide_Escape_Len + 4;
   List_Count_At : constant := 2;
   Counted_Len_At : constant := 2;
   List_Tag_At : constant := 3;
   List_Items_At : constant := 4;
   Short_Item_Len : constant := 2;
   Long_Item_Len : constant := 3;
   Reference_Items : constant U8 := 1;
   Object_Items : constant U8 := 2;
   Object_Class_At : constant := 4;
   Object_Oid_Tag_At : constant := 6;
   Object_Oid_At : constant := 7;
   Reference_Oid_At : constant := 4;
   Flag_Set_Value : constant := 1;
   Max_List_Items : constant := 16#ff#;
   Max_Class : constant := 16#ffff#;
   Open_End : constant U32 := U32'Last;
   Max_Rows : constant := U32_Last - 2;

   type Shape is (Object, List, Number, Counted, Reference, Token);

   function Code (S : Shape) return U8 is (U8 (Shape'Pos (S)));

   function Is_Shape (Raw : U8) return Boolean is (Raw <= Shape'Pos (Shape'Last));

   function Shape_Of (Raw : U8) return Shape is (Shape'Val (Raw)) with
     Pre => Is_Shape (Raw);

   function Opens (Raw : U8) return Boolean is (Raw = Code (Object) or else Raw = Code (List));

   type Form_Bit is (Long_Length, Wide_Oid, Unclosed, Opcode, Flag_Set, Short_List, Bare_Oid, Void_Oid);

   function Bit (F : Form_Bit) return U8 is (2 ** Form_Bit'Pos (F));

   function Has (Form : U8; F : Form_Bit) return Boolean is ((Form / Bit (F)) mod 2 = 1);

   function With_Bit (Form : U8; F : Form_Bit; On : Boolean) return U8 is
     (if On and then not Has (Form, F) then Form + Bit (F) else Form);

   Form_Mask : constant U8 := 2 ** (Form_Bit'Pos (Form_Bit'Last) + 1) - 1;

   type Item_Kind is (Number_Item, Oid_Item, Wide_Oid_Item, Number_Fa_Item);

   function Code (K : Item_Kind) return U32 is (U32 (Item_Kind'Pos (K)));

   function Page_Of (Id : U16) return U8 is (U8 ((Id / Page_Shift) mod U8_Modulus));

   function Id_Byte (Id : U16) return U8 is (U8 (Id mod Page_Shift));

   function Id_Of (Lead : U8; Low : U8) return U16 is (U16 (Lead and Page_Mask) * Page_Shift + U16 (Low));

   function Is_List_Tag (B : U8) return Boolean is (B = Short_Tag or else B = Oid_Tag or else B = Number_Tag);

   function Is_Listed (B : U8; Encoding : Stream_Encoding) return Boolean is
     (Is_List_Tag (B) or else (Encoding = C_Encoding and then B = Void_Oid_Tag));

   function Holds_Oid (B : U8; Encoding : Stream_Encoding) return Boolean is
     (B = Oid_Tag or else (Encoding = C_Encoding and then B = Void_Oid_Tag));

   function Oid_Written (Form : U8) return Boolean is (not Has (Form, Bare_Oid) and then not Has (Form, Void_Oid));

   function Oid_Tag_Of (Form : U8) return U8 is (if Has (Form, Void_Oid) then Void_Oid_Tag else Oid_Tag);

   type Id_List is array (Positive range <>) of U16;

   Four_Value_Ids : constant Id_List :=
     [16#1f#, 16#22#, 16#23#, 16#2d#, 16#4a#, 16#4c#, 16#5f#, 16#7a#, 16#87#, 16#8b#, 16#d6#, 16#10d#, 16#129#, 16#163#,
      16#164#];

   Four_Values : constant := 4;

   function Calls_For_Four (Id : U16) return Boolean is (for some X of Four_Value_Ids => X = Id);

   function Is_Token_Lead (B : U8) return Boolean is
     (B <= Plain_Last
      and then B /= Marker
      and then B /= Reference_Strict
      and then not (B >= Number_Fixed and then B <= Number_Fixed + Max_Number_Page)
      and then not (B >= Close_First and then B <= Close_Last));

   function Is_Wide (Value : U32; Form : U8) return Boolean is (Value >= Narrow_Limit or else Has (Form, Wide_Oid));

   function Oid_Len (Wide : Boolean) return Big is (if Wide then Wide_Oid_Len else Narrow_Oid_Len);
   type Length_Width is (Byte_Width, Half_Width, Word_Width);

   Half_Marker : constant U8 := 16#ff#;
   Word_Marker : constant U8 := 16#fe#;
   Max_Byte_Length : constant := 16#fd#;
   Max_Half_Length : constant := 16#ffff#;

   function Width_Of_Marker (Marker : U8) return Length_Width is
     (if Marker = Half_Marker then Half_Width elsif Marker = Word_Marker then Word_Width else Byte_Width);

   function Needed_Width (Len : Big) return Length_Width is
     (if Len <= Max_Byte_Length then Byte_Width elsif Len <= Max_Half_Length then Half_Width else Word_Width);

   function Written_Width (Len : Big; Long : Boolean) return Length_Width is
     (if Long and then Needed_Width (Len) /= Word_Width then Length_Width'Succ (Needed_Width (Len))
      else Needed_Width (Len));

   function Width_Bytes (W : Length_Width) return Big is
     (case W is
        when Byte_Width => 0,
        when Half_Width => Be16_Size,
        when Word_Width => Be32_Size);

end Lw.Heap_Format;
