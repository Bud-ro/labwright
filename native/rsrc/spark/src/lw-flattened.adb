with Lw.Octets; use Lw.Octets;
with Lw.Maps;

package body Lw.Flattened is

   Length_Word      : constant := 4;
   Handle           : constant := 4;
   Time_Stamp_Width : constant := 16;
   Waveform_Head    : constant := 24;
   Error_Head       : constant := 5;
   Fixed_Point_Size : constant := 8;
   Path_Head        : constant := 8;
   Class_Level      : constant := 8;
   Min_Attribute    : constant := 8;
   Table_Dimensions : constant := 8;
   Widest           : constant := 32;
   Class_Name_Pad   : constant := 4;
   Block_Size_At    : constant := 0;
   Block_Client_At  : constant := 4;
   Block_Head       : constant := 6;
   Dimension_Mask   : constant U32 := 16#7fff_ffff#;
   Digit_Bits       : constant := 16;
   Decimal          : constant := 10;
   Packed_Mask      : constant U32 := 16#7fff_ffff#;

   type Path_Magic is (Magic_P, Magic_T, Magic_H);

   Path_Magic_Value : constant array (Path_Magic) of U8 :=
     [Magic_P => Character'Pos ('P'), Magic_T => Character'Pos ('T'), Magic_H => Character'Pos ('H')];

   Path_Form_At     : constant := 3;
   Path_First_Form  : constant U8 := Character'Pos ('0');
   Path_Last_Form   : constant U8 := Character'Pos ('2');

   type Flavor is
     (Old_Float64_Waveform, Int16_Waveform, Float64_Waveform, Float32_Waveform, Time_Stamp, Digital_Data,
      Digital_Waveform, Dynamic_Data, Float_Ext_Waveform, Uint8_Waveform, Uint16_Waveform, Uint32_Waveform,
      Int8_Waveform, Int32_Waveform, Complex64_Waveform, Complex128_Waveform, Complex_Ext_Waveform, Int64_Waveform,
      Uint64_Waveform);

   Flavor_Value : constant array (Flavor) of U32 :=
     [Old_Float64_Waveform => 16#01#, Int16_Waveform => 16#02#, Float64_Waveform => 16#03#,
      Float32_Waveform => 16#05#, Time_Stamp => 16#06#, Digital_Data => 16#07#, Digital_Waveform => 16#08#,
      Dynamic_Data => 16#09#, Float_Ext_Waveform => 16#0a#, Uint8_Waveform => 16#0b#, Uint16_Waveform => 16#0c#,
      Uint32_Waveform => 16#0d#, Int8_Waveform => 16#0e#, Int32_Waveform => 16#0f#, Complex64_Waveform => 16#10#,
      Complex128_Waveform => 16#11#, Complex_Ext_Waveform => 16#12#, Int64_Waveform => 16#13#,
      Uint64_Waveform => 16#14#];

   subtype Waveform_Flavor is Flavor with
     Static_Predicate => Waveform_Flavor not in Time_Stamp | Digital_Data | Digital_Waveform | Dynamic_Data;

   Sample_Width : constant array (Flavor) of U64 :=
     [Old_Float64_Waveform => 8, Int16_Waveform => 2, Float64_Waveform => 8, Float32_Waveform => 4,
      Time_Stamp => 0, Digital_Data => 0, Digital_Waveform => 0, Dynamic_Data => 0, Float_Ext_Waveform => 16,
      Uint8_Waveform => 1, Uint16_Waveform => 2, Uint32_Waveform => 4, Int8_Waveform => 1, Int32_Waveform => 4,
      Complex64_Waveform => 8, Complex128_Waveform => 16, Complex_Ext_Waveform => 32, Int64_Waveform => 8,
      Uint64_Waveform => 8];

   Double_Width : constant U64 := 8;

   type Flattened_Refnum is (Imaq, Visa, Ivi, User_Defined_Tag, User_Defined_Tag_Flattened, Class_Instance_Kind);

   Flattened_Refnum_Value : constant array (Flattened_Refnum) of U32 :=
     [Imaq => 16#0b#, Visa => 16#0e#, Ivi => 16#0f#, User_Defined_Tag => 16#15#,
      User_Defined_Tag_Flattened => 16#1d#, Class_Instance_Kind => 16#1e#];

   Half_Mask : constant U32 := 16#ffff#;

   function Version_Of (Word : U32) return Version is
      Major_Byte : constant Big := Big (Word / 2 ** 24);
      Minor_Byte : constant Big := Big ((Word / 2 ** 16) mod 2 ** 8);
   begin
      return (Major => (Major_Byte / Digit_Bits) * Decimal + Major_Byte mod Digit_Bits,
              Minor => Minor_Byte / Digit_Bits);
   end Version_Of;

   procedure Fail (F : out Fault_State; Len : Length; At_Offset : Big) is
   begin
      F := (Failed => True, At_Pos => Big'Min (At_Offset, Len));
   end Fail;

   procedure Member (S : Scope; Index : U32; Len : Length; At_Offset : Big; F : in out Fault_State; Row : out Big) is
   begin
      Row := 0;
      if Big (Index) >= S.Count or else S.First + Big (Index) > U32_Last then
         Fail (F, Len, At_Offset);
         return;
      end if;
      Row := S.First + Big (Index);
   end Member;

   procedure Packed_Word (Data : Byte_Array; At_Offset : Big; Value : out U32; After : out Big; Found : out Boolean) is
      High : U16;
   begin
      Value := 0;
      After := At_Offset;
      Found := False;
      if At_Offset > Data'Length - Lw.Maps.Short_Len then
         return;
      end if;
      High := Be16 (Data, At_Offset);
      if High < Lw.Maps.Long_Flag then
         Value := U32 (High);
         After := At_Offset + Lw.Maps.Short_Len;
         Found := True;
         return;
      end if;
      if At_Offset > Data'Length - Lw.Maps.Long_Len then
         return;
      end if;
      Value := Be32 (Data, At_Offset) and Packed_Mask;
      After := At_Offset + Lw.Maps.Long_Len;
      Found := True;
   end Packed_Word;

   function Coded (Code : U8; B : Code_Byte) return Boolean is (Code = Code_Value (B));

   function Scalar_Width (Code : U8) return Big is
     (if Coded (Code, I8) or else Coded (Code, U8_Code) or else Coded (Code, Enum_U8) or else Coded (Code, Boolean_Code) then 1
      elsif Coded (Code, I16) or else Coded (Code, U16_Code) or else Coded (Code, Enum_U16) or else Coded (Code, Boolean_U16)
      then 2
      elsif Coded (Code, Lw.Types.I32) or else Coded (Code, U32_Code) or else Coded (Code, Sgl) or else Coded (Code, Enum_U32)
        or else Coded (Code, Unit_Sgl)
      then 4
      elsif Coded (Code, I64) or else Coded (Code, U64_Code) or else Coded (Code, Dbl) or else Coded (Code, Complex_Sgl)
        or else Coded (Code, Unit_Dbl) or else Coded (Code, Unit_Complex_Sgl)
      then 8
      elsif Coded (Code, Ext) or else Coded (Code, Complex_Dbl) or else Coded (Code, Unit_Ext)
        or else Coded (Code, Unit_Complex_Dbl)
      then 16
      else Widest);

   function Is_Unit (Code : U8) return Boolean is
     (Coded (Code, Unit_Sgl) or else Coded (Code, Unit_Dbl) or else Coded (Code, Unit_Ext) or else Coded (Code, Unit_Complex_Sgl)
      or else Coded (Code, Unit_Complex_Dbl) or else Coded (Code, Unit_Complex_Ext));

   function Leaf_Ready (Data : Byte_Array; F : Fault_State; At_Offset : Big) return Boolean is
     (Data'First = 0 and then not F.Failed and then F.At_Pos <= Data'Length and then At_Offset in 0 .. Data'Length);

   function Leaf_Done (Data : Byte_Array; F : Fault_State; Finish : Big) return Boolean is
     (Data'First = 0 and then F.At_Pos <= Data'Length and then Finish in 0 .. Data'Length);

   procedure Fixed (Data : Byte_Array; At_Offset : Big; N : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset) and then N >= 0,
     Post => Leaf_Done (Data, F, Finish)
   is
   begin
      Finish := At_Offset;
      if N > Data'Length - At_Offset then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Finish := At_Offset + N;
   end Fixed;

   function Narrow (N : U64) return Length is (Length (N)) with
     Pre => N <= U64 (U32_Last);

   procedure Fixed_Wide (Data : Byte_Array; At_Offset : Big; N : U64; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset),
     Post => Leaf_Done (Data, F, Finish)
   is
      Size : Length;
   begin
      Finish := At_Offset;
      if N > U64 (U32_Last) then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Size := Narrow (N);
      if Size > Data'Length - At_Offset then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Finish := At_Offset + Size;
   end Fixed_Wide;

   procedure Word (Data : Byte_Array; At_Offset : Big; F : in out Fault_State; Value : out U32) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset),
     Post => F.At_Pos <= Data'Length and then (if not F.Failed then At_Offset <= Data'Length - Length_Word)
   is
   begin
      Value := 0;
      if At_Offset > Data'Length - Length_Word then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Value := Be32 (Data, At_Offset);
   end Word;

   procedure Counted (Data : Byte_Array; At_Offset : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset),
     Post => Leaf_Done (Data, F, Finish)
   is
      Len : U32;
   begin
      Finish := At_Offset;
      Word (Data, At_Offset, F, Len);
      if F.Failed then
         return;
      end if;
      Fixed_Wide (Data, At_Offset + Length_Word, U64 (Len), F, Finish);
   end Counted;

   procedure Path_End (Data : Byte_Array; At_Offset : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset),
     Post => Leaf_Done (Data, F, Finish)
   is
      Form : U8;
   begin
      Finish := At_Offset;
      if At_Offset > Data'Length - Path_Head then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Form := Data (At_Offset + Path_Form_At);
      if Data (At_Offset) /= Path_Magic_Value (Magic_P) or else Data (At_Offset + 1) /= Path_Magic_Value (Magic_T)
        or else Data (At_Offset + 2) /= Path_Magic_Value (Magic_H) or else Form not in Path_First_Form .. Path_Last_Form
      then
         Fail (F, Data'Length, At_Offset);
         return;
      end if;
      Fixed_Wide (Data, At_Offset + Path_Head, U64 (Be32 (Data, At_Offset + Length_Word)), F, Finish);
   end Path_End;

   procedure Error_Cluster_End (Data : Byte_Array; At_Offset : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, At_Offset),
     Post => Leaf_Done (Data, F, Finish)
   is
      At_Pos : Big;
   begin
      Finish := At_Offset;
      Fixed (Data, At_Offset, Error_Head, F, At_Pos);
      if F.Failed then
         return;
      end if;
      Counted (Data, At_Pos, F, Finish);
   end Error_Cluster_End;

   procedure Digital_Table_End (Data : Byte_Array; Start : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, Start),
     Post => Leaf_Done (Data, F, Finish)
   is
      Transitions : U32;
      Rows        : U32;
      Columns     : U32;
      At_Pos      : Big;
   begin
      Finish := Start;
      Word (Data, Start, F, Transitions);
      if F.Failed then
         return;
      end if;
      Fixed_Wide (Data, Start + Length_Word, Length_Word * U64 (Transitions), F, At_Pos);
      if F.Failed then
         return;
      end if;
      Word (Data, At_Pos, F, Rows);
      if F.Failed then
         return;
      end if;
      Word (Data, At_Pos + Length_Word, F, Columns);
      if F.Failed then
         return;
      end if;
      Fixed_Wide (Data, At_Pos + Table_Dimensions, U64 (Rows) * U64 (Columns), F, Finish);
   end Digital_Table_End;

   procedure Waveform_Body (Data : Byte_Array; Start : Big; Sample : U64; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, Start) and then Sample <= Widest,
     Post => Leaf_Done (Data, F, Finish)
   is
      Count  : U32;
      At_Pos : Big;
   begin
      Finish := Start;
      Fixed (Data, Start, Waveform_Head, F, At_Pos);
      if F.Failed then
         return;
      end if;
      Word (Data, At_Pos, F, Count);
      if F.Failed then
         return;
      end if;
      Fixed_Wide (Data, At_Pos + Length_Word, U64 (Count) * Sample, F, At_Pos);
      if F.Failed then
         return;
      end if;
      Error_Cluster_End (Data, At_Pos, F, Finish);
   end Waveform_Body;

   procedure Class_End (Data : Byte_Array; Start : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, Start),
     Post => Leaf_Done (Data, F, Finish)
   is
      Levels : U32;
      At_Pos : Big;
      First  : U32;
      Second : U32 := 1;
      Single : Boolean := False;
   begin
      Finish := Start;
      Word (Data, Start, F, Levels);
      if F.Failed then
         return;
      end if;
      At_Pos := Start + Length_Word;
      if Levels = 0 then
         Finish := At_Pos;
         return;
      end if;
      if At_Pos >= Data'Length then
         Fail (F, Data'Length, At_Pos);
         return;
      end if;
      Fixed (Data, At_Pos, ((Big (Data (At_Pos)) + Class_Name_Pad) / Class_Name_Pad) * Class_Name_Pad, F, At_Pos);
      if F.Failed then
         return;
      end if;
      if Levels = 1 then
         Word (Data, At_Pos, F, First);
         if F.Failed then
            return;
         end if;
         if First = 0 then
            Word (Data, At_Pos + Length_Word, F, Second);
            if F.Failed then
               return;
            end if;
         end if;
         Single := First = 0 and then Second = 0;
      end if;
      Fixed_Wide (Data, At_Pos, Class_Level * U64 (Levels), F, At_Pos);
      if F.Failed or else Single then
         Finish := At_Pos;
         return;
      end if;
      for K in 1 .. Big (Levels) loop
         pragma Loop_Invariant (Leaf_Ready (Data, F, At_Pos));
         Counted (Data, At_Pos, F, At_Pos);
         exit when F.Failed;
      end loop;
      Finish := At_Pos;
   end Class_End;

   procedure Refnum_End (Data : Byte_Array; Kind : U32; Start : Big; F : in out Fault_State; Finish : out Big) with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, Start),
     Post => Leaf_Done (Data, F, Finish)
   is
      K      : constant U32 := Kind and Half_Mask;
      At_Pos : Big;
   begin
      Finish := Start;
      if K = Flattened_Refnum_Value (Imaq) or else K = Flattened_Refnum_Value (Visa)
        or else K = Flattened_Refnum_Value (Ivi) or else K = Flattened_Refnum_Value (User_Defined_Tag)
      then
         Counted (Data, Start, F, Finish);
      elsif K = Flattened_Refnum_Value (User_Defined_Tag_Flattened) then
         Counted (Data, Start, F, At_Pos);
         for Part in 1 .. 2 loop
            pragma Loop_Invariant (Leaf_Done (Data, F, At_Pos));
            exit when F.Failed;
            Counted (Data, At_Pos, F, At_Pos);
         end loop;
         if F.Failed then
            return;
         end if;
         Fixed (Data, At_Pos, Handle, F, At_Pos);
         if F.Failed then
            return;
         end if;
         Counted (Data, At_Pos, F, Finish);
      elsif K = Flattened_Refnum_Value (Class_Instance_Kind) then
         Class_End (Data, Start, F, Finish);
      else
         Fixed (Data, Start, Handle, F, Finish);
      end if;
   end Refnum_End;

   procedure Empty_End (C : Context; Data : Byte_Array; Code : U8; Start : Big; F : in out Fault_State; Finish : out Big)
   with
     Pre  => Data'First = 0 and then Leaf_Ready (Data, F, Start),
     Post => Leaf_Done (Data, F, Finish)
   is
   begin
      Finish := Start;
      if Coded (Code, Void_Type) then
         return;
      elsif Coded (Code, Boolean_Code) or else Coded (Code, Boolean_U16) then
         Fixed (Data, Start, Scalar_Width (Code), F, Finish);
      elsif Coded (Code, C_String) then
         Fixed (Data, Start, Handle, F, Finish);
      elsif not At_Least (C.Saved, Pooled_Variant) then
         Fixed (Data, Start, Handle, F, Finish);
      end if;
   end Empty_End;

   procedure Flavor_Of (Value : U32; Found : out Boolean; Which : out Flavor) is
   begin
      Found := False;
      Which := Time_Stamp;
      for V in Flavor loop
         if Flavor_Value (V) = Value then
            Found := True;
            Which := V;
            return;
         end if;
      end loop;
   end Flavor_Of;

   procedure Repeated
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      Row        : Big;
      Count      : Big;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 3));

   procedure Array_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then L <= Max_Depth,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 1));

   procedure Cluster_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then L <= Max_Depth,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 1));

   procedure Measure_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Kind       : U32;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then L <= Max_Depth,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 1));

   procedure Other_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   with
     Pre               => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length and then L <= Max_Depth,
     Post              => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 1));

   procedure Repeated
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      Row        : Big;
      Count      : Big;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      At_Pos : Big := Start;
      Next   : Big;
   begin
      for K in 1 .. Count loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then At_Pos in 0 .. Data'Length);
         Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, Row, At_Pos, L,
                    Next);
         exit when not Ready (W) or else Next = At_Pos;
         At_Pos := Next;
      end loop;
      Finish := At_Pos;
   end Repeated;

   procedure Array_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      Element : Big;
      Reps    : Length;
      Count   : U64 := 1;
      Dim     : U32;
      At_Pos  : Big := Start;
   begin
      Finish := Start;
      if Coded (T.Code, Array_Data_Pointer) then
         Fixed (Data, Start, Handle, W.F, Finish);
         return;
      end if;
      if not Coded (T.Code, Array_Code) then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      Member (S, T.A, Data'Length, Start, W.F, Element);
      if W.F.Failed then
         return;
      end if;
      for K in 1 .. Big (T.Words_Count) loop
         pragma Loop_Invariant (Leaf_Ready (Data, W.F, At_Pos));
         Word (Data, At_Pos, W.F, Dim);
         if W.F.Failed then
            return;
         end if;
         Dim := Dim and Dimension_Mask;
         Count := (if Dim /= 0 and then Count > U64'Last / U64 (Dim) then U64'Last else Count * U64 (Dim));
         At_Pos := At_Pos + Length_Word;
      end loop;
      Finish := At_Pos;
      if Count > U64 (U32_Last) then
         Fail (W.F, Data'Length, At_Pos);
         return;
      end if;
      Reps := Narrow (Count);
      if Reps > Data'Length - At_Pos then
         Fail (W.F, Data'Length, At_Pos);
         return;
      end if;
      Repeated (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, Element, Reps,
                At_Pos, L + 1, Finish);
   end Array_End;

   procedure Cluster_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      At_Pos : Big := Start;
      Slot   : Big;
      Row    : Big;
   begin
      for K in 0 .. Big (T.Words_Count) - 1 loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then At_Pos in 0 .. Data'Length);
         Slot := Big (T.Words_First) + K;
         if Slot >= W.Counts.Word_Count then
            Fail (W.F, Data'Length, At_Pos);
            exit;
         end if;
         Member (S, Words (Slot).Value, Data'Length, At_Pos, W.F, Row);
         exit when W.F.Failed;
         Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, Row, At_Pos,
                    L + 1, At_Pos);
         exit when not Ready (W);
      end loop;
      Finish := At_Pos;
   end Cluster_End;

   procedure Measure_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Kind       : U32;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      Found  : Boolean;
      Which  : Flavor;
      At_Pos : Big;
      Count  : U32;
   begin
      Finish := Start;
      Flavor_Of (Kind and Half_Mask, Found, Which);
      if not Found then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      case Which is
         when Time_Stamp =>
            Fixed (Data, Start, Time_Stamp_Width, W.F, Finish);
         when Digital_Data =>
            Digital_Table_End (Data, Start, W.F, Finish);
         when Digital_Waveform =>
            Fixed (Data, Start, Waveform_Head, W.F, At_Pos);
            if not W.F.Failed then
               Digital_Table_End (Data, At_Pos, W.F, At_Pos);
            end if;
            if not W.F.Failed then
               Error_Cluster_End (Data, At_Pos, W.F, At_Pos);
            end if;
            if not W.F.Failed then
               Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, At_Pos,
                            L + 1, Finish);
            end if;
         when Dynamic_Data =>
            Word (Data, Start, W.F, Count);
            if W.F.Failed then
               return;
            end if;
            At_Pos := Start + Length_Word;
            if Big (Count) > (Data'Length - At_Pos) / Waveform_Head then
               Fail (W.F, Data'Length, At_Pos);
               return;
            end if;
            for K in 1 .. Big (Count) loop
               pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                      and then Ready (W) and then At_Pos in 0 .. Data'Length);
               Waveform_Body (Data, At_Pos, Double_Width, W.F, At_Pos);
               exit when W.F.Failed;
               Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, At_Pos,
                            L + 1, At_Pos);
               exit when not Ready (W);
            end loop;
            Finish := At_Pos;
         when Waveform_Flavor =>
            Waveform_Body (Data, Start, Sample_Width (Which), W.F, At_Pos);
            if not W.F.Failed then
               Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, At_Pos,
                            L + 1, Finish);
            end if;
      end case;
   end Measure_End;

   procedure Other_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      T          : Type_Row;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      Rest   : constant Span := T.Rest;
      Client : Big;
   begin
      Finish := Start;
      if Is_Unit (T.Code) then
         Fixed (Data, Start, Scalar_Width (T.Code), W.F, Finish);
      elsif Coded (T.Code, Void_Block) or else Coded (T.Code, Alignment_Marker) then
         Finish := Start;
      elsif Coded (T.Code, Fixed_Point) then
         Fixed (Data, Start, Fixed_Point_Size, W.F, Finish);
      elsif Coded (T.Code, Block) or else Coded (T.Code, Aligned_Block) then
         if Rest.Len < Block_Client_At or else not Fits (Pool'Length, Big (Rest.First), Big (Rest.Len)) then
            Fail (W.F, Data'Length, Start);
            return;
         end if;
         Fixed_Wide (Data, Start, U64 (Be32 (Pool, Big (Rest.First) + Block_Size_At)), W.F, Finish);
      elsif Coded (T.Code, Repeated_Block) then
         if Rest.Len < Block_Head or else not Fits (Pool'Length, Big (Rest.First), Big (Rest.Len)) then
            Fail (W.F, Data'Length, Start);
            return;
         end if;
         Member (S, U32 (Be16 (Pool, Big (Rest.First) + Block_Client_At)), Data'Length, Start, W.F, Client);
         if W.F.Failed then
            return;
         end if;
         Repeated (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, Client,
                   Big (Be32 (Pool, Big (Rest.First) + Block_Size_At)), Start, L + 1, Finish);
      else
         Fail (W.F, Data'Length, Start);
      end if;
   end Other_End;

   procedure Value_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      S          : Scope;
      Row        : Big;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      T : Type_Row;
   begin
      Finish := Start;
      if L > Max_Depth or else W.Steps = 0 then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      W.Steps := W.Steps - 1;
      if Row not in 0 .. W.Counts.Type_Count - 1 then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      T := Types (Row);
      if T.Shape > Shape'Pos (Shape'Last) then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      case Shape'Val (T.Shape) is
         when Empty_Shape =>
            if Coded (T.Code, Variant) then
               Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Start, L + 1,
                            Finish);
            else
               Empty_End (C, Data, T.Code, Start, W.F, Finish);
            end if;
         when Numeric | Enumeration =>
            Fixed (Data, Start, Scalar_Width (T.Code), W.F, Finish);
         when Text_Shape =>
            if Coded (T.Code, Path) then
               Path_End (Data, Start, W.F, Finish);
            else
               Counted (Data, Start, W.F, Finish);
            end if;
         when Tag =>
            Counted (Data, Start, W.F, Finish);
         when Array_Shape =>
            Array_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, T, Start, L,
                       Finish);
         when Cluster =>
            Cluster_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, T, Start, L,
                         Finish);
         when Measure =>
            Measure_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, T.A, Start, L,
                         Finish);
         when Refnum =>
            Refnum_End (Data, T.A, Start, W.F, Finish);
         when Pointer =>
            Fixed (Data, Start, Handle, W.F, Finish);
         when Typedef =>
            if Big (T.B) >= W.Counts.Type_Count then
               Fail (W.F, Data'Length, Start);
            else
               Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, Big (T.B),
                          Start, L + 1, Finish);
            end if;
         when Other =>
            Other_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, S, T, Start, L,
                       Finish);
         when Func | Poly =>
            Fail (W.F, Data'Length, Start);
      end case;
   end Value_End;

   procedure Own_Types
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Start      : Big;
      Count      : U32;
      Own        : out Scope;
      Finish     : out Big)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then Start in 0 .. Data'Length,
     Post => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Finish in 0 .. Data'Length
   is
      Mark : constant Tables := W.Counts;
      Run  : Fault_State;
   begin
      Own := (First => Mark.Type_Count, Count => 0);
      W.Counts.Pending_Count := 0;
      Decode_Run
        (Data, C.Base, Flattened_Properties, Start, Big (Count), Types, Words, Texts, Deviations, Pend_Row, Pend_At,
         Pend_End, W.Counts, Finish, Run, W.State);
      if W.State /= Ok then
         return;
      end if;
      if not Run.Failed then
         Decode_Bases
           (Data, C.Base, Flattened_Properties, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, W.Counts,
            Run, W.State);
      end if;
      if W.State /= Ok then
         return;
      end if;
      if Run.Failed then
         W.Counts := Mark;
         Fail (W.F, Data'Length, Run.At_Pos);
         return;
      end if;
      Own.Count := Big (Count);
   end Own_Types;

   procedure Own_Variant
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      L          : Level;
      At_Pos     : in out Big)
   with
     Pre                => Data'First = 0 and then Pool'First = 0 and then Types'First = 0 and then Words'First = 0
       and then Texts'First = 0 and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0
       and then Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then Ready (W) and then At_Pos in 0 .. Data'Length and then L <= Max_Depth,
     Post               => Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
       and then At_Pos in 0 .. Data'Length,
     Subprogram_Variant => (Decreases => Variant_Measure (L, 2))
   is
      Value : U32;
      Found : Boolean;
      Row   : Big;
      Mark  : Tables;
      Own   : Scope;
   begin
      Word (Data, At_Pos, W.F, Value);
      if W.F.Failed then
         return;
      end if;
      Mark := W.Counts;
      Own_Types (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, At_Pos + Length_Word,
                 Value, Own, At_Pos);
      if not Ready (W) then
         return;
      end if;
      Packed_Word (Data, At_Pos, Value, At_Pos, Found);
      if not Found then
         W.Counts := Mark;
         Fail (W.F, Data'Length, At_Pos);
         return;
      end if;
      if Value /= 0 then
         Packed_Word (Data, At_Pos, Value, At_Pos, Found);
         if not Found then
            W.Counts := Mark;
            Fail (W.F, Data'Length, At_Pos);
            return;
         end if;
         Member (Own, Value, Data'Length, At_Pos, W.F, Row);
         if not W.F.Failed then
            Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, Own, Row,
                       At_Pos, L + 1, At_Pos);
         end if;
      end if;
      if W.State /= Ok then
         return;
      end if;
      W.Counts := Mark;
   end Own_Variant;

   procedure Variant_End
     (C          : Context;
      W          : in out Walk;
      Data       : Byte_Array;
      Pool       : Byte_Array;
      Types      : in out Type_Array;
      Words      : in out Word_Array;
      Texts      : in out Text_Array;
      Deviations : in out Deviation_Array;
      Pend_Row   : in out U32_Array;
      Pend_At    : in out U32_Array;
      Pend_End   : in out U32_Array;
      Start      : Big;
      L          : Level;
      Finish     : out Big)
   is
      Saved_Word : U32;
      At_Pos     : Big;
      Value      : U32;
      Found      : Boolean;
      Slot       : Big;
      Row        : Big;
      Attributes : U32;
   begin
      Finish := Start;
      if L > Max_Depth then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      Word (Data, Start, W.F, Saved_Word);
      if W.F.Failed then
         return;
      end if;
      if not At_Least (Version_Of (Saved_Word), Variant_First) then
         Fail (W.F, Data'Length, Start);
         return;
      end if;
      At_Pos := Start + Length_Word;
      if not C.Flattened and then At_Least (Version_Of (Saved_Word), Pooled_Variant) then
         Packed_Word (Data, At_Pos, Value, At_Pos, Found);
         if not Found then
            Fail (W.F, Data'Length, At_Pos);
            return;
         end if;
         if Value /= 0 then
            if not C.Top_Known or else Big (Value) > C.Top_Count then
               Fail (W.F, Data'Length, At_Pos);
               return;
            end if;
            Slot := C.Top_First + Big (Value) - 1;
            if Slot >= W.Counts.Word_Count then
               Fail (W.F, Data'Length, At_Pos);
               return;
            end if;
            Member (C.Pooled, Words (Slot).Value, Data'Length, At_Pos, W.F, Row);
            if W.F.Failed then
               return;
            end if;
            Value_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, C.Pooled, Row,
                       At_Pos, L + 1, At_Pos);
            if not Ready (W) then
               return;
            end if;
         end if;
      else
         Own_Variant (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, L, At_Pos);
         if not Ready (W) then
            return;
         end if;
      end if;
      Word (Data, At_Pos, W.F, Attributes);
      if W.F.Failed then
         return;
      end if;
      At_Pos := At_Pos + Length_Word;
      if Big (Attributes) > (Data'Length - At_Pos) / Min_Attribute then
         Fail (W.F, Data'Length, At_Pos);
         return;
      end if;
      for K in 1 .. Big (Attributes) loop
         pragma Loop_Invariant (Sound (C, W, Data, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End)
                                and then Ready (W) and then At_Pos in 0 .. Data'Length);
         Counted (Data, At_Pos, W.F, At_Pos);
         exit when W.F.Failed;
         Variant_End (C, W, Data, Pool, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End, At_Pos, L + 1,
                      At_Pos);
         exit when not Ready (W);
      end loop;
      Finish := At_Pos;
   end Variant_End;

end Lw.Flattened;
