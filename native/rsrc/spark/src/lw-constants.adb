with Lw.Heap_Format;     use Lw.Heap_Format;
with Lw.Octets;          use Lw.Octets;
with Lw.Graph_Ids;       use Lw.Graph_Ids;
with Lw.Graph_Query;     use Lw.Graph_Query;
with Lw.Constant_Codes;  use Lw.Constant_Codes;
with Lw.Constant_Decode; use Lw.Constant_Decode;

package body Lw.Constants is

   Word : constant := 4;
   Printable_First : constant U8 := 16#20#;
   Printable_End : constant U8 := 16#7f#;
   Escaped_Len : constant := 16#ff#;
   Long_Head_Min : constant := 4;
   Short_String_Min : constant := 5;
   Rect_Len : constant := 8;
   Tiny_String : constant := 2;
   Tiny_Slack : constant := 8;
   Item_Depth : constant := 16;
   Guessed_Text_Len : constant := 4;
   Guessed_Text_Payload : constant := 8;
   Max_Bool_Bytes : constant := 2;
   Sign_Byte : constant U8 := 16#80#;
   Int_Certain_Ceil : constant := 16#80_0000#;
   F64_Len : constant := 8;
   Path_Head : constant := 8;
   Path_Fixed : constant := 12;
   Path_Kind_At : constant := 8;
   Path_Count_At : constant := 10;
   Path_Magic : constant U32 := 16#5054_4830#;
   Path_Type_Relative : constant := 1;
   Double_Floor : constant F64_Bits := 16#3d71_9799_812d_ea11#;
   Double_Ceil : constant F64_Bits := 16#426d_1a94_a200_0000#;
   Zero_Short : constant := 5;
   Zero_Long : constant := 9;
   Scalar_Bytes : constant := 4;

   function Printable (B : U8) return Boolean is (B >= Printable_First and then B < Printable_End);

   function All_Printable (Src : Byte_Array; From : Big; Len : Big) return Boolean is
     (Src'First = 0 and then (for all K in 0 .. Len - 1 => Printable (Src (From + K))))
   with Pre => Fits (Src'Length, From, Len);

   function All_Zero (Src : Byte_Array; From : Big; Len : Big) return Boolean is
     (Src'First = 0 and then (for all K in 0 .. Len - 1 => Src (From + K) = 0))
   with Pre => Fits (Src'Length, From, Len);

   function Valid_Items (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean is
      I    : Big := 0;
      L    : Big;
      Any  : Boolean := False;
   begin
      while I < Len loop
         pragma Loop_Invariant (I in 0 .. Len - 1);
         pragma Loop_Variant (Increases => I);
         L := Big (Pool (At_Offset + I));
         I := I + 1;
         if L /= 0 then
            if L > Len - I or else not All_Printable (Pool, At_Offset + I, L) then
               return False;
            end if;
            I := I + L;
            Any := True;
         end if;
      end loop;
      return Any;
   end Valid_Items;

   function Record_In (Records : Record_Array; Pool : Byte_Array; Rec_Row : U32) return Boolean is
     (Records'First = 0 and then Pool'First = 0 and then Rec_Row /= None and then Big (Rec_Row) < Records'Length
      and then Fits (Pool'Length, Big (Records (Big (Rec_Row)).Value), Big (Records (Big (Rec_Row)).Extent)));

   procedure Walk_Text
     (Records : Record_Array; Pool : Byte_Array; Rec_Row : U32; Found : out Boolean; Text : out Span)
   with
     Pre => Records'First = 0 and then Pool'First = 0 and then Rec_Row /= None and then Big (Rec_Row) < Records'Length
   is
      Rec     : constant Record_Row := Records (Big (Rec_Row));
      At_Byte : constant Big := Big (Rec.Value);
      Len     : constant Big := Big (Rec.Extent);
      N       : Big;
      Str_Len : Big;
   begin
      Found := False;
      Text := Empty;
      if Rec.Shape /= Code (Counted) or else not Fits (Pool'Length, At_Byte, Len) then
         return;
      end if;
      if Has (Rec.Form, Long_Length) or else Len >= Escaped_Len then
         if Len < Long_Head_Min then
            return;
         end if;
         N := Big (Be32 (Pool, At_Byte));
         Str_Len := Big'Min (N, Len - Word);
         if Str_Len = 0 or else not All_Printable (Pool, At_Byte + Word, Str_Len) then
            return;
         end if;
         Found := True;
         Text := (First => U32 (At_Byte + Word), Len => U32 (Str_Len));
         return;
      end if;
      if Len = Rect_Len or else Len < Short_String_Min then
         return;
      end if;
      N := Big (Be32 (Pool, At_Byte));
      if N < 1 or else N > Len - Word then
         return;
      end if;
      if N <= Tiny_String and then Len - Word - N >= Tiny_Slack then
         return;
      end if;
      if not All_Printable (Pool, At_Byte + Word, N) then
         return;
      end if;
      Found := True;
      Text := (First => U32 (At_Byte + Word), Len => U32 (N));
   end Walk_Text;

   function Has_Items (Records : Record_Array; Pool : Byte_Array; Facts : Facts_Array; R : Big) return Boolean is
     (Records'First = 0 and then Pool'First = 0 and then Record_In (Records, Pool, Facts (R).String_Table)
      and then Valid_Items (Pool, Big (Records (Big (Facts (R).String_Table)).Value),
                            Big (Records (Big (Facts (R).String_Table)).Extent)))
   with Pre => Facts'First = 0 and then R in 0 .. Facts'Length - 1 and then Pool'First = 0;

   function Subtree_Has_Items
     (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; R : Big;
      Depth   : Natural) return Boolean
   with
     Pre                => Records'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0 and then Depth <= Item_Depth,
     Subprogram_Variant => (Decreases => Item_Depth - Depth);

   function Subtree_Has_Items
     (Records : Record_Array; Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; R : Big;
      Depth   : Natural) return Boolean
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      if Has_Items (Records, Pool, Facts, R) then
         return True;
      end if;
      if Depth >= Item_Depth then
         return False;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Subtree_Has_Items (Records, Pool, Objects, Facts, C, Depth + 1) then
            return True;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return False;
   end Subtree_Has_Items;

   procedure Relative_Body (Src : Byte_Array; F : Flat; Found : out Boolean; Content : out Big) with
     Pre  => Src'First = 0 and then Fits_Flat (Src, F),
     Post => (if Found then Content in 0 .. F.Len - Path_Head)
   is
      Stop  : Big;
      Count : Big;
      At_P  : Big := Path_Fixed;
   begin
      Found := False;
      Content := 0;
      if F.Len < Path_Fixed or else Be32 (Src, F.Base) /= Path_Magic then
         return;
      end if;
      Content := Big (Be32 (Src, F.Base + Word));
      if Content > F.Len - Path_Head then
         return;
      end if;
      Stop := Path_Head + Content;
      Count := Big (Be16 (Src, F.Base + Path_Count_At));
      if Be16 (Src, F.Base + Path_Kind_At) /= Path_Type_Relative or else Count < 1 or else Stop <= Path_Fixed then
         return;
      end if;
      for K in 1 .. Count loop
         pragma Loop_Invariant (At_P in Path_Fixed .. Stop);
         if At_P >= Stop then
            return;
         end if;
         if Big (Src (F.Base + At_P)) > Stop - At_P - 1 then
            return;
         end if;
         At_P := At_P + 1 + Big (Src (F.Base + At_P));
      end loop;
      Found := At_P = Stop;
   end Relative_Body;

   function Be_Value (Src : Byte_Array; F : Flat) return U64 with
     Pre => Src'First = 0 and then Fits_Flat (Src, F) and then F.Len <= 8
   is
      V : U64 := 0;
   begin
      for K in 0 .. F.Len - 1 loop
         V := V * 256 + U64 (Src (F.Base + K));
      end loop;
      return V;
   end Be_Value;

   procedure Guess_Number
     (Records : Record_Array;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      R       : Big;
      Carrier : U16;
      Src     : Byte_Array;
      F       : Flat;
      Row     : in out Constant_Row)
   with
     Pre => Records'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0 and then Src'First = 0 and then Fits_Flat (Src, F)
   is
      Is_Numeric : constant Boolean := Of_Class (Carrier, Numeric);
      V          : U64;
      Bits       : F64_Bits;
   begin
      if not Is_Numeric and then not Subtree_Has_Items (Records, Pool, Objects, Facts, R, 0) then
         return;
      end if;
      if F.Scalar then
         if F.Len = 0 or else F.Len > Scalar_Bytes then
            return;
         end if;
         V := Be_Value (Src, F);
         if V /= 0 and then (Src (F.Base) >= Sign_Byte or else V >= Int_Certain_Ceil) then
            return;
         end if;
         Row.Kind := Code (Integer_Kind);
         Row.Integer := To_I64 (V);
         return;
      end if;
      if not Is_Numeric then
         return;
      end if;
      if (F.Len = Zero_Short or else F.Len = Zero_Long) and then All_Zero (Src, F.Base, F.Len) then
         Row.Kind := Code (Integer_Kind);
         Row.Integer := 0;
         return;
      end if;
      if F.Len = F64_Len then
         Bits := F64_Bits (Be_Value (Src, F));
         if not Finite (Bits) then
            return;
         end if;
         if (Bits and not Sign_Bit) = 0
           or else ((Bits and not Sign_Bit) >= Double_Floor and then (Bits and not Sign_Bit) <= Double_Ceil)
         then
            Row.Kind := Code (Float_Kind);
            Row.Number := Bits;
         end if;
      end if;
   end Guess_Number;

   procedure Guess
     (Records : Record_Array;
      Pool    : Byte_Array;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      R       : Big;
      Src     : Byte_Array;
      F       : Flat;
      Row     : in out Constant_Row)
   with
     Pre => Records'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0 and then Src'First = 0 and then Fits_Flat (Src, F)
   is
      Carrier : U16;
      Found   : Boolean;
      Content : Big;
      V       : U64;
   begin
      if Child_End (Objects, R) = R + 1 then
         return;
      end if;
      Carrier := Class_Of (Objects, R + 1);
      if Of_Class (Carrier, Path_Control) then
         if F.Scalar then
            return;
         end if;
         Relative_Body (Src, F, Found, Content);
         if Found then
            Row.Kind := Code (Path_Kind);
            Row.Text := (First => F.Span_At + Path_Head, Len => U32 (Content));
         end if;
      elsif Of_Class (Carrier, String_Control) then
         if F.Scalar or else F.Len /= Guessed_Text_Payload or else Be32 (Src, F.Base) /= Guessed_Text_Len
           or else not All_Printable (Src, F.Base + Word, Guessed_Text_Len)
         then
            return;
         end if;
         Row.Kind := Code (Text_Kind);
         Row.Text := (First => F.Span_At + Word, Len => Guessed_Text_Len);
      elsif Of_Class (Carrier, Boolean_Control) then
         if not F.Scalar or else F.Len > Max_Bool_Bytes then
            return;
         end if;
         V := Be_Value (Src, F);
         if V > 1 then
            return;
         end if;
         Row.Kind := Code (Boolean_Kind);
         Row.Integer := To_I64 (V);
      elsif Of_Class (Carrier, Enum_Ring) or else Of_Class (Carrier, Type_Definition)
        or else Of_Class (Carrier, Numeric)
      then
         Guess_Number (Records, Pool, Objects, Facts, R, Carrier, Src, F, Row);
      end if;
   end Guess;

   procedure Shown_Label (Pool : Byte_Array; Objects : Object_Row_Array; R : Big; Label : out Span; Short : out U32) with
     Pre => Has_Row (Objects, R) and then Pool'First = 0
   is
      Stop  : constant Big := Child_End (Objects, R);
      Shell : Big := R + 1;
      Part  : Big;
      Inner : Big;
      T     : Span;
   begin
      Label := Empty;
      Short := 0;
      while Shell < Stop loop
         pragma Loop_Invariant (Shell > R and then Shell < Objects'Length);
         pragma Loop_Variant (Increases => Shell);
         Inner := Child_End (Objects, Shell);
         Part := Shell + 1;
         while Part < Inner loop
            pragma Loop_Invariant (Part > Shell and then Part < Objects'Length);
            pragma Loop_Variant (Increases => Part);
            if Of_Class (Class_Of (Objects, Part), Text_Label) then
               if Objects (Part).Label.Len /= 0 then
                  T := Trimmed_Label (Pool, Objects, Part);
                  if T.Len /= 0 then
                     Label := T;
                     return;
                  end if;
               elsif Objects (Part).Short_Text /= 0 then
                  Short := Objects (Part).Short_Text;
                  return;
               end if;
            end if;
            Part := Child_End (Objects, Part);
         end loop;
         Shell := Child_End (Objects, Shell);
      end loop;
   end Shown_Label;

   function First_Shown (Objects : Object_Row_Array; Facts : Facts_Array; R : Big) return U32 with
     Pre => Has_Row (Objects, R) and then Facts'First = 0 and then Facts'Length = Objects'Length
   is
      Stop  : constant Big := Child_End (Objects, R);
      Shell : Big := R + 1;
   begin
      while Shell < Stop loop
         pragma Loop_Invariant (Shell > R and then Shell < Objects'Length);
         pragma Loop_Variant (Increases => Shell);
         if Of_Class (Class_Of (Objects, Shell), Array_Control) then
            return Facts (Shell).First_Shown;
         end if;
         Shell := Child_End (Objects, Shell);
      end loop;
      return 0;
   end First_Shown;

   function Display_Format (Objects : Object_Row_Array; Facts : Facts_Array; P : Big) return U32 is
     (if Of_Class (Class_Of (Objects, P), Numeric_Display) then Facts (P).Format_Style else 0)
   with Pre => Has_Row (Objects, P) and then Facts'First = 0 and then Facts'Length = Objects'Length;

   function Format_Of (Objects : Object_Row_Array; Facts : Facts_Array; R : Big) return U32 with
     Pre => Has_Row (Objects, R) and then Facts'First = 0 and then Facts'Length = Objects'Length
   is
      Stop  : constant Big := Child_End (Objects, R);
      T     : Big := R + 1;
      P     : Big;
      Inner : Big;
      Last  : U32 := 0;
   begin
      while T < Stop loop
         pragma Loop_Invariant (T > R and then T < Objects'Length);
         pragma Loop_Variant (Increases => T);
         Inner := Child_End (Objects, T);
         P := T + 1;
         while P < Inner loop
            pragma Loop_Invariant (P > T and then P < Objects'Length);
            pragma Loop_Variant (Increases => P);
            if Display_Format (Objects, Facts, P) /= 0 then
               return Display_Format (Objects, Facts, P);
            end if;
            P := Child_End (Objects, P);
         end loop;
         T := Child_End (Objects, T);
      end loop;
      for D in R + 1 .. Stop - 1 loop
         if Display_Format (Objects, Facts, D) /= 0 then
            Last := Display_Format (Objects, Facts, D);
         end if;
      end loop;
      return Last;
   end Format_Of;

   procedure Decode_Value
     (Records  : Record_Array;
      Pool     : Byte_Array;
      Objects  : Object_Row_Array;
      Facts    : Facts_Array;
      Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      R        : Big;
      Src      : Byte_Array;
      F        : Flat;
      Rec_Row  : U32;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made)
   with
     Pre  => Records'First = 0 and then Types'First = 0 and then Words'First = 0 and then Dims'First = 0
       and then Parts'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0 and then Src'First = 0 and then Fits_Flat (Src, F)
       and then Rec_Row /= None and then Big (Rec_Row) < Records'Length and then Fits_Made (M, Elements, Dims, Parts),
     Post => Fits_Made (M, Elements, Dims, Parts)
   is
      Ok         : Boolean := False;
      Walk_Found : Boolean;
      Walk       : Span;
   begin
      if Objects (R).Type_Of /= None then
         Typed (Types, Words, Pools, Src, Pool, F, Objects (R).Type_Of, Row, Elements, Dims, Parts, M, Ok);
      end if;
      if Ok then
         Row.By_Type := 1;
         return;
      end if;
      Row.Kind := Code (Undecoded);
      Walk_Text (Records, Pool, Rec_Row, Walk_Found, Walk);
      Guess (Records, Pool, Objects, Facts, R, Src, F, Row);
      if Row.Kind = Code (Text_Kind) or else Row.Kind = Code (Path_Kind) then
         if Walk_Found then
            Row.Text := Walk;
         end if;
      elsif Row.Kind = Code (Undecoded) and then Walk_Found then
         Row.Kind := Code (Text_Kind);
         Row.Text := Walk;
      end if;
      if Row.Kind = Code (Path_Kind) then
         Path_Parts (Pool, Row, Parts, M);
      end if;
   end Decode_Value;

   procedure One_Constant
     (Records  : Record_Array;
      Pool     : Byte_Array;
      Objects  : Object_Row_Array;
      Facts    : Facts_Array;
      Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      R        : Big;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Row      : out Constant_Row)
   with
     Pre  => Records'First = 0 and then Types'First = 0 and then Words'First = 0 and then Dims'First = 0
       and then Parts'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Pool'First = 0 and then Fits_Made (M, Elements, Dims, Parts),
     Post => Fits_Made (M, Elements, Dims, Parts)
   is
      Rec_Row : constant U32 := Facts (R).Const_Value;
      Rec     : Record_Row;
      Buf     : Byte_Array (0 .. Scalar_Bytes - 1) := [others => 0];
      Label   : Span;
      Short   : U32;
   begin
      Row := Blank (U32 (R), Objects (R).Type_Of);
      Shown_Label (Pool, Objects, R, Label, Short);
      Row.Label := Label;
      Row.Label_Short := Short;
      Row.Format := Format_Of (Objects, Facts, R);
      Row.First_Shown := First_Shown (Objects, Facts, R);
      if Rec_Row = None or else Big (Rec_Row) >= Records'Length then
         return;
      end if;
      Rec := Records (Big (Rec_Row));
      if Rec.Shape = Code (Lw.Heap_Format.Number) then
         if Rec.Extent = 0 or else Rec.Extent > Scalar_Bytes or else Has (Rec.Form, Flag_Set) then
            return;
         end if;
         Put_Be32 (Buf, 0, Rec.Value);
         Decode_Value (Records, Pool, Objects, Facts, Types, Words, Pools, R, Buf,
                       (Scalar => True, Base => Scalar_Bytes - Big (Rec.Extent), Len => Big (Rec.Extent),
                        Span_At => 0), Rec_Row, Row, Elements, Dims, Parts, M);
      elsif Rec.Shape = Code (Counted) and then Fits (Pool'Length, Big (Rec.Value), Big (Rec.Extent)) then
         Row.Raw := (First => Rec.Value, Len => Rec.Extent);
         Decode_Value (Records, Pool, Objects, Facts, Types, Words, Pools, R, Pool,
                       (Scalar => False, Base => Big (Rec.Value), Len => Big (Rec.Extent), Span_At => Rec.Value),
                       Rec_Row, Row, Elements, Dims, Parts, M);
      end if;
   end One_Constant;

   procedure Copy_Dims
     (Dims : Word_Array; From : U32; Count : U32; Dims_Out : in out Word_Array; N : in out Constant_Counts)
   with
     Pre  => Dims'First = 0 and then Dims_Out'First = 0 and then N.Dims <= Dims_Out'Length,
     Post => N.Dims <= Dims_Out'Length and then N.Rows = N.Rows'Old and then N.Parts = N.Parts'Old
   is
   begin
      if Big (From) + Big (Count) > Dims'Length or else Big (Count) > Dims_Out'Length - N.Dims then
         N.Failed := True;
         return;
      end if;
      for K in 0 .. Big (Count) - 1 loop
         Dims_Out (N.Dims + K) := Dims (Big (From) + K);
      end loop;
      N.Dims := N.Dims + Big (Count);
   end Copy_Dims;

   procedure Copy_Parts
     (Parts : Text_Array; From : U32; Count : U32; Parts_Out : in out Text_Array; N : in out Constant_Counts)
   with
     Pre  => Parts'First = 0 and then Parts_Out'First = 0 and then N.Parts <= Parts_Out'Length,
     Post => N.Parts <= Parts_Out'Length and then N.Rows = N.Rows'Old and then N.Dims = N.Dims'Old
   is
   begin
      if Big (From) + Big (Count) > Parts'Length or else Big (Count) > Parts_Out'Length - N.Parts then
         N.Failed := True;
         return;
      end if;
      for K in 0 .. Big (Count) - 1 loop
         Parts_Out (N.Parts + K) := Parts (Big (From) + K);
      end loop;
      N.Parts := N.Parts + Big (Count);
   end Copy_Parts;

   procedure Copy_Elements
     (Elements : Constant_Row_Array; From : U32; Count : U32; Rows : in out Constant_Row_Array;
      N        : in out Constant_Counts)
   with
     Pre  => Elements'First = 0 and then Rows'First = 0 and then N.Rows <= Rows'Length,
     Post => N.Rows <= Rows'Length and then N.Rows >= N.Rows'Old and then N.Dims = N.Dims'Old
       and then N.Parts = N.Parts'Old
   is
   begin
      if Big (From) + Big (Count) > Elements'Length or else Big (Count) > Rows'Length - N.Rows then
         N.Failed := True;
         return;
      end if;
      for K in 0 .. Big (Count) - 1 loop
         Rows (N.Rows + K) := Elements (Big (From) + K);
      end loop;
      N.Rows := N.Rows + Big (Count);
   end Copy_Elements;

   procedure Lay_Out
     (Elements   : Constant_Row_Array;
      Dims       : Word_Array;
      Parts      : Text_Array;
      Rows       : in out Constant_Row_Array;
      Dims_Out   : in out Word_Array;
      Parts_Out  : in out Text_Array;
      Parts_Base : Length;
      N          : in out Constant_Counts)
   with
     Pre  => Elements'First = 0 and then Dims'First = 0 and then Parts'First = 0 and then Rows'First = 0
       and then Dims_Out'First = 0 and then Parts_Out'First = 0 and then N.Rows <= Rows'Length
       and then N.Dims <= Dims_Out'Length and then N.Parts <= Parts_Out'Length,
     Post => N.Rows <= Rows'Length and then N.Dims <= Dims_Out'Length and then N.Parts <= Parts_Out'Length
   is
      I   : Big := 0;
      Row : Constant_Row;
      At_Out : Length;
   begin
      while I < N.Rows loop
         pragma Loop_Invariant (I in 0 .. N.Rows - 1 and then N.Rows <= Rows'Length and then N.Dims <= Dims_Out'Length
                                and then N.Parts <= Parts_Out'Length);
         pragma Loop_Variant (Increases => I);
         Row := Rows (I);
         if Row.Dims_Count /= 0 then
            At_Out := N.Dims;
            Copy_Dims (Dims, Row.Dims_First, Row.Dims_Count, Dims_Out, N);
            Row.Dims_First := U32 (At_Out);
         end if;
         if Row.Parts_Count /= 0 then
            At_Out := N.Parts;
            Copy_Parts (Parts, Row.Parts_First, Row.Parts_Count, Parts_Out, N);
            Row.Parts_First := U32'Mod (At_Out + Parts_Base);
         end if;
         if Row.Elements_Count /= 0 then
            At_Out := N.Rows;
            Copy_Elements (Elements, Row.Elements_First, Row.Elements_Count, Rows, N);
            Row.Elements_First := U32 (At_Out);
         end if;
         Rows (I) := Row;
         I := I + 1;
      end loop;
   end Lay_Out;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Types      : Type_Array;
      Words      : Word_Array;
      Pools      : Pool_Array;
      Elements   : in out Constant_Row_Array;
      Dims       : in out Word_Array;
      Parts      : in out Text_Array;
      Rows       : in out Constant_Row_Array;
      Dims_Out   : in out Word_Array;
      Parts_Out  : in out Text_Array;
      Parts_Base : Length;
      N          : out Constant_Counts)
   is
      M   : Made := (Elements => 0, Dims => 0, Parts => 0, Failed => False);
      Row : Constant_Row;
   begin
      N := (Rows => 0, Dims => 0, Parts => 0, Failed => False);
      for R in Objects'Range loop
         pragma Loop_Invariant (N.Rows <= Rows'Length and then N.Dims = 0 and then N.Parts = 0
                                and then Fits_Made (M, Elements, Dims, Parts));
         if Of_Class (Objects (R).Class_Code, Constant_Node) and then In_Diagram (Objects, R) then
            One_Constant (Records, Pool, Objects, Facts, Types, Words, Pools, R, Elements, Dims, Parts, M, Row);
            if N.Rows = Rows'Length then
               N.Failed := True;
               return;
            end if;
            Rows (N.Rows) := Row;
            N.Rows := N.Rows + 1;
         end if;
      end loop;
      Lay_Out (Elements, Dims, Parts, Rows, Dims_Out, Parts_Out, Parts_Base, N);
      N.Failed := N.Failed or else M.Failed;
   end Build;

end Lw.Constants;
