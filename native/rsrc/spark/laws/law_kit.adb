with Ada.Strings.Fixed;
with Interfaces.C; use Interfaces.C;

package body Law_Kit is

   use Interfaces.C.Strings;

   function Raw (D : Doc; T : unsigned_short; Count : access unsigned) return Byte_View_Access with
     Import, Convention => C, External_Name => "lw_rows";

   function Pool (D : Doc; Len : access size_t) return Byte_View_Access with
     Import, Convention => C, External_Name => "lw_pool";

   function Count_Of (D : Doc; T : Table_Id) return U32 is
      N : aliased unsigned := 0;
      P : constant Byte_View_Access := Raw (D, unsigned_short (Header_Code (T)), N'Access);
   begin
      return (if P = null then 0 else U32 (N));
   end Count_Of;

   function Layer_Of (T : Table_Id) return Layer is
      Info : constant Info_Access := Describe (T);
   begin
      return Layer'Val (Integer (Info.Layer));
   end Layer_Of;

   function Table_Name (T : Table_Id) return String is (Value (Describe (T).Table));

   function Raw_Rows (D : Doc; T : Table_Id; Count : out U32) return Byte_View_Access is
      N : aliased unsigned := 0;
      P : constant Byte_View_Access := Raw ((if Layer_Of (T) = Catalogue then No_Doc else D), unsigned_short (Header_Code (T)), N'Access);
   begin
      Count := (if P = null then 0 else U32 (N));
      return P;
   end Raw_Rows;

   package body Rows_Of is
      function Get_Raw (D : Doc; T : unsigned_short; Count : access unsigned) return Row_Access with
        Import, Convention => C, External_Name => "lw_rows";

      function Get (C : Context; Count : out U32) return Row_Access is
         N : aliased unsigned := 0;
         P : constant Row_Access := Get_Raw ((if Layer_Of (Table) = Catalogue then No_Doc else C.Document), unsigned_short (Header_Code (Table)), N'Access);
      begin
         Count := (if P = null then 0 else U32 (N));
         return P;
      end Get;
   end Rows_Of;

   function Pool_Text (D : Doc; Content : Span) return String is
      Len : aliased size_t := 0;
      P   : constant Byte_View_Access := Pool (D, Len'Access);
   begin
      if P = null or else Content.Len = 0 or else U64 (Content.First) + U64 (Content.Len) > U64 (Len) then
         return "";
      end if;
      return R : String (1 .. Natural (Content.Len)) do
         for K in R'Range loop
            R (K) := Character'Val (P (U64 (Content.First) + U64 (K - 1)));
         end loop;
      end return;
   end Pool_Text;

   function Text (C : Context; Content : Span) return String is (Pool_Text (C.Document, Content));

   function Pool_View (C : Context; Len : out U64) return Byte_View_Access is
      N : aliased size_t := 0;
      P : constant Byte_View_Access := Pool (C.Document, N'Access);
   begin
      Len := U64 (N);
      return P;
   end Pool_View;

   function Catalogue_Text (Content : Span) return String is (Pool_Text (No_Doc, Content));

   procedure Record_Failure (C : in out Context; Where : String; Message : String) is
      St : State renames States (C.Law);
   begin
      St.Violations := St.Violations + 1;
      C.Violated := True;
      if Natural (St.Examples.Length) < Shown_Limit then
         St.Examples.Append (To_String (C.Path) & " " & Where & ": " & Message);
      end if;
   end Record_Failure;

   procedure Fail (C : in out Context; T : Table_Id; Row : U32; Message : String) is
   begin
      Record_Failure (C, (if Row = None then Table_Name (T) else Table_Name (T) & "[" & Img (U64 (Row)) & "]"), Message);
   end Fail;

   procedure Fail_Census (C : in out Context; Message : String) is
   begin
      Record_Failure (C, "census", Message);
   end Fail_Census;

   procedure Tally (C : in out Context; Key : U64; N : U64 := 1) is
      use Tally_Maps;
      M : Map renames States (C.Law).Tallies;
      P : constant Cursor := M.Find (Key);
   begin
      if Has_Element (P) then
         M.Replace_Element (P, Element (P) + N);
      else
         M.Insert (Key, N);
      end if;
   end Tally;

   function Img (V : U64) return String is
      R : constant String := U64'Image (V);
   begin
      return R (R'First + 1 .. R'Last);
   end Img;

   function Img (V : I32) return String is
      R : constant String := I32'Image (V);
   begin
      return (if V < 0 then R else R (R'First + 1 .. R'Last));
   end Img;

   Hex_Digits : constant String := "0123456789abcdef";

   Radix : constant := 16;

   function Hex (V : U64) return String is
      R : String (1 .. Radix + 2);
      K : Natural := R'Last;
      X : U64 := V;
   begin
      loop
         R (K) := Hex_Digits (Natural (X mod Radix) + 1);
         K := K - 1;
         X := X / Radix;
         exit when X = 0;
      end loop;
      return "0x" & R (K + 1 .. R'Last);
   end Hex;

   Byte_Bits : constant := 8;

   First_Printable : constant := 16#20#;

   Delete : constant := 16#7f#;

   function Fourcc_Text (V : U32) return String is
      R : String (1 .. 4);
   begin
      for K in R'Range loop
         declare
            B : constant U32 := (V / 2 ** (Byte_Bits * (4 - K))) mod 2 ** Byte_Bits;
         begin
            R (K) := (if B >= First_Printable and B < Delete then Character'Val (B) else '?');
         end;
      end loop;
      return R;
   end Fourcc_Text;

   function Fourcc (Text : String) return U32 is
      V : U32 := 0;
   begin
      for Ch of Text loop
         V := V * 2 ** Byte_Bits + Character'Pos (Ch);
      end loop;
      return V;
   end Fourcc;

   type Enum_Row is record
      Type_Name : Span;
      Name      : Span;
      Doc_Text  : Span;
      Value     : unsigned;
      Is_Flag   : unsigned;
   end record with
     Convention => C;

   package Enum_Rows is new Rows_Of (Enum_Row, T_Enum_Value);

   function Enum_Name (Type_Name : String; Value : U64; Found : out Boolean) return String is
      N : U32;
      E : constant Enum_Rows.Row_Access := Enum_Rows.Get ((others => <>), N);
   begin
      Found := False;
      for K in 0 .. Row_Index (N) - 1 loop
         if U64 (E (K).Value) = Value and then Catalogue_Text (E (K).Type_Name) = Type_Name then
            Found := True;
            return Catalogue_Text (E (K).Name);
         end if;
      end loop;
      return "";
   end Enum_Name;

   function Key_Text (L : Law; Key : U64) return String is
   begin
      case L.Key is
         when Fourcc_Key =>
            return Fourcc_Text (U32 (Key mod 2 ** 32));
         when Hex_Key =>
            return Hex (Key);
         when Enum_Key =>
            declare
               Found : Boolean;
               Name  : constant String := Enum_Name (L.Key_Enum.all, Key, Found);
            begin
               return (if Found then Name else Img (Key));
            end;
         when Table_Key =>
            if Key < U64 (Table_Count) then
               return Value (Describe (unsigned_short (Key)).Table);
            end if;
            return Img (Key);
         when Named_Key =>
            declare
               Names : constant String := L.Key_Enum.all;
               From  : Natural := Names'First;
               Index : U64 := 0;
            begin
               for K in Names'Range loop
                  if Names (K) = ',' then
                     if Index = Key then
                        return Names (From .. K - 1);
                     end if;
                     Index := Index + 1;
                     From := K + 1;
                  end if;
               end loop;
               return (if Index = Key then Names (From .. Names'Last) else Img (Key));
            end;
         when Field_Key =>
            declare
               Info  : constant Info_Access := Describe (L.Needs (L.Needs'First));
               Index : constant U64 := Key / Field_Shift;
            begin
               if Index < U64 (Info.Field_Count) then
                  return Value (Info.Fields (Natural (Index)).Name) & "=" & Hex (Key mod Field_Shift);
               end if;
               return Img (Key);
            end;
         when Number_Key =>
            return Img (Key);
      end case;
   end Key_Text;

   procedure Tally_Fields (C : in out Context; T : Table_Id; Names : String) is
      N    : U32;
      Rows : constant Byte_View_Access := Raw_Rows (C.Document, T, N);
      Info : constant Info_Access := Describe (T);
      F    : Field_Info;
   begin
      for I in 0 .. Natural (Info.Field_Count) - 1 loop
         F := Info.Fields (I);
         if Ada.Strings.Fixed.Index ("," & Names & ",", "," & Value (F.Name) & ",") /= 0 then
            for K in 1 .. U64 (N) loop
               Tally (C, U64 (I) * Field_Shift
                      + Field_Value (Rows, (K - 1) * U64 (Info.Row_Size) + U64 (F.Offset), Natural (F.Size)));
            end loop;
         end if;
      end loop;
   end Tally_Fields;

   function Field_Value (Rows : Byte_View_Access; At_Byte : U64; Size : Natural) return U64 is
      V : U64 := 0;
   begin
      for K in reverse 0 .. U64 (Size) - 1 loop
         V := V * 2 ** Byte_Bits + U64 (Rows (At_Byte + K));
      end loop;
      return V;
   end Field_Value;

end Law_Kit;
