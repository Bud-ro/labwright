with Lw.Constant_Codes; use Lw.Constant_Codes;
with Lw.Link_Paths; use Lw.Link_Paths;
with Lw.Path_Parts;
with Lw.Type_Views;

package body Lw.Constant_Decode is

   Word : constant := 4;
   Max_Dims : constant := 8;
   Zero_Pad : constant := 1;
   Boolean_Len : constant := 1;
   Timestamp_Seconds : constant := 8;
   Timestamp_Len : constant := 16;
   Path_Head : constant := 8;
   Path_Count_At : constant := 2;
   Path_Body_Head : constant := 4;
   Path_Magic : constant String := "PTH0";
   Byte_Unit : constant := 256;

   function Blank (Object : U32; Of_Type : U32) return Constant_Row is
     ((Object => Object, Type_Of => Of_Type, Kind => Code (Undecoded), By_Type => 0, Reserved => 0, First_Shown => 0,
       Integer => 0, Number => 0, Text => Empty, Raw => Empty, Label => Empty, Label_Short => 0, Format => 0,
       Elements_First => 0, Elements_Count => 0, Dims_First => 0, Dims_Count => 0, Parts_First => 0, Parts_Count => 0,
       Path_Base => Code (Other_Base), Reserved2 => 0, Fraction => 0));

   function Byte_At (Src : Byte_Array; F : Flat; P : Big) return U8 is (Src (F.Base + P))
   with Pre => Src'First = 0 and then Fits_Flat (Src, F) and then P in 0 .. F.Len - 1;

   function Be_Bytes (Src : Byte_Array; F : Flat; From : Big; Len : Scalar_Size) return U64 with
     Pre => Src'First = 0 and then Fits_Flat (Src, F) and then From >= 0 and then From <= F.Len - Len
   is
      V : U64 := 0;
   begin
      for K in 0 .. Len - 1 loop
         V := V * Byte_Unit + U64 (Byte_At (Src, F, From + K));
      end loop;
      return V;
   end Be_Bytes;

   function Word_At (Src : Byte_Array; F : Flat; From : Big) return Length is
     (Big (Byte_At (Src, F, From)) * 2 ** 24 + Big (Byte_At (Src, F, From + 1)) * 2 ** 16
      + Big (Byte_At (Src, F, From + 2)) * 2 ** 8 + Big (Byte_At (Src, F, From + 3)))
   with Pre => Src'First = 0 and then Fits_Flat (Src, F) and then From >= 0 and then From <= F.Len - Word;

   function All_Zero (Src : Byte_Array; F : Flat; Len : Big) return Boolean is
     (Src'First = 0 and then (for all K in 0 .. Len - 1 => Byte_At (Src, F, K) = 0))
   with Pre => Fits_Flat (Src, F) and then Len in 0 .. F.Len;

   function Half_Span (Size : Scalar_Size) return U64 is
     (case Size is
        when 1      => 2 ** 7,
        when 2      => 2 ** 15,
        when 3      => 2 ** 23,
        when 4      => 2 ** 31,
        when 5      => 2 ** 39,
        when 6      => 2 ** 47,
        when 7      => 2 ** 55,
        when others => 2 ** 63);

   function Number_At (Src : Byte_Array; F : Flat; From : Big; Raw : U8; Size : Scalar_Size) return Number with
     Pre => Src'First = 0 and then Fits_Flat (Src, F) and then From >= 0 and then From <= F.Len - Size
   is
      V : constant U64 := Be_Bytes (Src, F, From, Size);
   begin
      if Is_Code (Raw, Sgl_Code) and then Size = 4 then
         return (Is_Float => True, Int => 0, Bits => Widened (U32'Mod (V)));
      elsif Is_Code (Raw, Dbl_Code) and then Size = 8 then
         return (Is_Float => True, Int => 0, Bits => F64_Bits (V));
      elsif Signed_Code (Raw) and then Size in 1 .. 7 and then V >= Half_Span (Size) then
         return (Is_Float => False, Int => To_I64 (V - Half_Span (Size) * 2), Bits => 0);
      end if;
      return (Is_Float => False, Int => To_I64 (V), Bits => 0);
   end Number_At;

   procedure Set_Value (Row : in out Constant_Row; N : Number) is
   begin
      if N.Is_Float then
         Row.Kind := Code (Float_Kind);
         Row.Number := N.Bits;
      else
         Row.Kind := Code (Integer_Kind);
         Row.Integer := N.Int;
      end if;
   end Set_Value;

   function Pool_Of (Pools : Pool_Array; Row : Big; Index : U32) return U32 is
   begin
      for P of Pools loop
         if Row >= Big (P.Types_First) and then Row - Big (P.Types_First) < Big (P.Types_Count) + Big (P.Nested_Count) then
            if Index < P.Types_Count and then Big (P.Types_First) + Big (Index) < U32_Last then
               return U32 (Big (P.Types_First) + Big (Index));
            end if;
            return None;
         end if;
      end loop;
      return None;
   end Pool_Of;

   procedure Take (F : Flat; Stop : Big; At_Pos : in out Big; Len : Big; From : out Big; Ok : out Boolean) with
     Pre  => Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Len >= 0,
     Post => At_Pos in At_Pos'Old .. Stop and then From = At_Pos'Old
       and then (if Ok then At_Pos = From + Len and then From + Len <= Stop else At_Pos = At_Pos'Old)
   is
   begin
      From := At_Pos;
      Ok := Len <= Stop - At_Pos;
      if Ok then
         At_Pos := At_Pos + Len;
      end if;
   end Take;

   function Components_Fill (Src : Byte_Array; F : Flat; From : Big; Len : Big) return Boolean with
     Pre => Src'First = 0 and then Fits_Flat (Src, F) and then From >= 0 and then Len >= 0 and then From <= F.Len - Len
   is
      Count : Big;
      At_Pos : Big := Path_Body_Head;
   begin
      if Len < Path_Body_Head then
         return False;
      end if;
      Count := Big (Byte_At (Src, F, From + Path_Count_At)) * Byte_Unit + Big (Byte_At (Src, F, From + Path_Count_At + 1));
      for K in 1 .. Count loop
         pragma Loop_Invariant (At_Pos in Path_Body_Head .. Len);
         if At_Pos >= Len then
            return False;
         end if;
         At_Pos := At_Pos + 1 + Big (Byte_At (Src, F, From + At_Pos));
         if At_Pos > Len then
            return False;
         end if;
      end loop;
      return At_Pos = Len;
   end Components_Fill;

   function Has_Magic (Src : Byte_Array; F : Flat; From : Big) return Boolean is
     (Src'First = 0 and then (for all K in 0 .. Path_Magic'Length - 1 =>
        Byte_At (Src, F, From + Big (K)) = Character'Pos (Path_Magic (Path_Magic'First + K))))
   with Pre => Fits_Flat (Src, F) and then From >= 0 and then From <= F.Len - Path_Magic'Length;

   procedure Path_Parts
     (Pool  : Byte_Array;
      Row   : in out Constant_Row;
      Parts : in out Text_Array;
      M     : in out Made)
   is
      P     : Lw.Path_Parts.Part_State := (Made => M.Parts, Failed => M.Failed);
      Base  : Path_Base;
      First : constant Length := M.Parts;
   begin
      if Row.Text.Len = 0 or else not Fits (Pool'Length, Big (Row.Text.First), Big (Row.Text.Len)) then
         return;
      end if;
      Lw.Path_Parts.Decode (Pool, Row.Text, Parts, P, Base);
      M.Parts := P.Made;
      M.Failed := P.Failed;
      Row.Parts_First := U32 (First);
      Row.Parts_Count := U32 (M.Parts - First);
      Row.Path_Base := Code (Base);
   end Path_Parts;

   procedure Reserve
     (Of_Type : U32; Count : Big; Elements : in out Constant_Row_Array; M : in out Made; First : out Length;
      Ok       : out Boolean)
   with
     Pre  => Elements'First = 0 and then M.Elements <= Elements'Length and then Count >= 0,
     Post => M.Elements <= Elements'Length and then M.Dims = M.Dims'Old and then M.Parts = M.Parts'Old
       and then First = M.Elements'Old
       and then (if Ok then M.Elements = First + Count else M.Elements = M.Elements'Old)
   is
      E : Constant_Row := Blank (None, Of_Type);
   begin
      First := M.Elements;
      Ok := Count <= Elements'Length - M.Elements;
      if not Ok then
         M.Failed := True;
         return;
      end if;
      E.By_Type := 1;
      for K in 0 .. Count - 1 loop
         Elements (First + K) := E;
      end loop;
      M.Elements := First + Count;
   end Reserve;

   procedure Value
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Stop     : Big;
      At_Pos   : in out Big;
      Of_Type : U32;
      Depth    : Depth_Level;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre                => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F)
       and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Fits_Made (M, Elements, Dims, Parts),
     Post               => At_Pos in At_Pos'Old .. Stop and then Fits_Made (M, Elements, Dims, Parts),
     Subprogram_Variant => (Decreases => 3 * (Max_Depth + 1 - Depth));

   procedure Fill_Part
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Stop     : Big;
      At_Pos   : in out Big;
      Of_Type : U32;
      Slot     : Big;
      Depth    : Depth_Level;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre                => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F)
       and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Fits_Made (M, Elements, Dims, Parts)
       and then Slot in 0 .. Elements'Length - 1 and then Depth <= Max_Depth,
     Post               => At_Pos in At_Pos'Old .. Stop and then Fits_Made (M, Elements, Dims, Parts),
     Subprogram_Variant => (Decreases => 3 * (Max_Depth + 1 - Depth) - 2)
   is
      E    : Constant_Row := Elements (Slot);
      From : constant Big := At_Pos;
   begin
      E.Type_Of := Of_Type;
      Value (Types, Words, Pools, Src, Pool, F, Stop, At_Pos, Of_Type, Depth + 1, E, Elements, Dims, Parts, M, Ok);
      if not Ok then
         return;
      end if;
      E.Raw := Sub (F, From, At_Pos - From);
      if Slot < Elements'Length then
         Elements (Slot) := E;
      end if;
   end Fill_Part;

   procedure Read_Dims
     (Src    : Byte_Array;
      F      : Flat;
      Stop   : Big;
      At_Pos : in out Big;
      Rank   : U32;
      Dims   : in out Word_Array;
      M      : in out Made;
      Count  : out U64;
      Ok     : out Boolean)
   with
     Pre  => Src'First = 0 and then Fits_Flat (Src, F) and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop
       and then Dims'First = 0 and then M.Dims <= Dims'Length,
     Post => At_Pos in At_Pos'Old .. Stop and then M.Dims <= Dims'Length and then M.Elements = M.Elements'Old
       and then M.Parts = M.Parts'Old
   is
      Start : constant Big := At_Pos;
      From  : Big;
      W     : Length;
      N     : U64;
   begin
      Count := 1;
      Ok := True;
      for K in 1 .. Rank loop
         pragma Loop_Invariant (At_Pos in Start .. Stop and then M.Dims <= Dims'Length
                                and then M.Elements = M.Elements'Loop_Entry and then M.Parts = M.Parts'Loop_Entry);
         Take (F, Stop, At_Pos, Word, From, Ok);
         if not Ok then
            return;
         end if;
         W := Word_At (Src, F, From);
         N := U64 (W);
         if N /= 0 and then Count > U64'Last / N then
            Ok := False;
            return;
         end if;
         Count := Count * N;
         if M.Dims = Dims'Length then
            M.Failed := True;
            Ok := False;
            return;
         end if;
         Dims (M.Dims) := (Value => U32 (W));
         M.Dims := M.Dims + 1;
      end loop;
   end Read_Dims;

   procedure Skip_Elements
     (F       : Flat;
      Stop    : Big;
      At_Pos  : in out Big;
      Count   : U64;
      Size    : Scalar_Size;
      Integer : out Lw.Table_Rows.I64;
      Ok      : out Boolean)
   with
     Pre  => Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Count <= U64 (Stop - At_Pos),
     Post => At_Pos in At_Pos'Old .. Stop
   is
      Total : constant Big := Big (Count);
   begin
      Integer := Lw.Table_Rows.I64 (Total);
      Ok := Total * Size <= Stop - At_Pos;
      if Ok then
         At_Pos := At_Pos + Total * Size;
      end if;
   end Skip_Elements;

   function Element_Size (Types : Type_Array; Of_Type : U32) return Scalar_Size is
     (if Big (Of_Type) >= Types'Length then 0
      elsif Is_Code (Types (Lw.Type_Views.Resolve (Types, Big (Of_Type))).Code, Boolean_Code) then Boolean_Len
      else Size_Of (Types (Lw.Type_Views.Resolve (Types, Big (Of_Type))).Code))
   with Pre => Types'First = 0;

   procedure Array_Value
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Stop     : Big;
      At_Pos   : in out Big;
      R        : Big;
      T        : Type_Row;
      Depth    : Depth_Level;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre                => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F)
       and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Fits_Made (M, Elements, Dims, Parts)
       and then Depth <= Max_Depth,
     Post               => At_Pos in At_Pos'Old .. Stop and then Fits_Made (M, Elements, Dims, Parts),
     Subprogram_Variant => (Decreases => 3 * (Max_Depth + 1 - Depth) - 1)
   is
      Element    : U32;
      Dims_First : constant Length := M.Dims;
      Count      : U64;
      First      : Length;
      Total      : Big;
      Start      : constant Big := At_Pos;
      Size       : Scalar_Size;
   begin
      Ok := False;
      if T.Shape /= Shape_Value (Array_Shape) or else T.Words_Count < 1 or else T.Words_Count > Max_Dims then
         return;
      end if;
      Element := Pool_Of (Pools, R, T.A);
      if Element = None then
         return;
      end if;
      Read_Dims (Src, F, Stop, At_Pos, T.Words_Count, Dims, M, Count, Ok);
      if not Ok then
         return;
      end if;
      Ok := False;
      if Count > U64 (Stop - At_Pos) then
         return;
      end if;
      Size := Element_Size (Types, Element);
      if Count > Element_Rows_Max and then Depth < Max_Depth and then Size > 0 then
         Skip_Elements (F, Stop, At_Pos, Count, Size, Row.Integer, Ok);
         if Ok then
            Row.Kind := Code (Array_Kind);
            Row.Dims_First := U32 (Dims_First);
            Row.Dims_Count := T.Words_Count;
         end if;
         return;
      end if;
      Reserve (Element, Big (Count), Elements, M, First, Ok);
      if not Ok then
         return;
      end if;
      Total := Big (Count);
      for K in 0 .. Total - 1 loop
         pragma Loop_Invariant (At_Pos in Start .. Stop and then Fits_Made (M, Elements, Dims, Parts)
                                and then First + Total <= Elements'Length);
         Fill_Part (Types, Words, Pools, Src, Pool, F, Stop, At_Pos, Element, First + K, Depth, Elements, Dims, Parts,
                    M, Ok);
         if not Ok then
            return;
         end if;
      end loop;
      Row.Kind := Code (Array_Kind);
      Row.Dims_First := U32 (Dims_First);
      Row.Dims_Count := T.Words_Count;
      Row.Integer := Lw.Table_Rows.I64 (Total);
      Row.Elements_First := U32 (First);
      Row.Elements_Count := U32 (Count);
      Ok := True;
   end Array_Value;

   procedure Cluster_Value
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Stop     : Big;
      At_Pos   : in out Big;
      R        : Big;
      T        : Type_Row;
      Depth    : Depth_Level;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre                => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F)
       and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop and then Fits_Made (M, Elements, Dims, Parts)
       and then Depth <= Max_Depth,
     Post               => At_Pos in At_Pos'Old .. Stop and then Fits_Made (M, Elements, Dims, Parts),
     Subprogram_Variant => (Decreases => 3 * (Max_Depth + 1 - Depth) - 1)
   is
      Members : constant Big := Big (T.Words_Count);
      Member  : U32;
      First   : Length;
      Start   : constant Big := At_Pos;
   begin
      Ok := False;
      if T.Shape /= Shape_Value (Cluster_Shape) or else Big (T.Words_First) + Members > Words'Length then
         return;
      end if;
      Reserve (None, Members, Elements, M, First, Ok);
      if not Ok then
         return;
      end if;
      for K in 0 .. Members - 1 loop
         pragma Loop_Invariant (At_Pos in Start .. Stop and then Fits_Made (M, Elements, Dims, Parts)
                                and then First + Members <= Elements'Length);
         Member := Pool_Of (Pools, R, Words (Big (T.Words_First) + K).Value);
         if Member = None then
            Ok := False;
            return;
         end if;
         Elements (First + K).Type_Of := Member;
         Fill_Part (Types, Words, Pools, Src, Pool, F, Stop, At_Pos, Member, First + K, Depth, Elements, Dims, Parts,
                    M, Ok);
         if not Ok then
            return;
         end if;
      end loop;
      Row.Kind := Code (Cluster_Kind);
      Row.Elements_First := U32 (First);
      Row.Elements_Count := U32 (Members);
      Ok := True;
   end Cluster_Value;

   procedure Path_Value
     (Src    : Byte_Array;
      Pool   : Byte_Array;
      F      : Flat;
      Stop   : Big;
      At_Pos : in out Big;
      Row    : in out Constant_Row;
      Parts  : in out Text_Array;
      M      : in out Made;
      Ok     : out Boolean)
   with
     Pre  => Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F) and then Stop in 0 .. F.Len
       and then At_Pos in 0 .. Stop and then Parts'First = 0 and then M.Parts <= Parts'Length,
     Post => At_Pos in At_Pos'Old .. Stop and then M.Parts <= Parts'Length and then M.Elements = M.Elements'Old
       and then M.Dims = M.Dims'Old
   is
      From    : Big;
      Content : Big;
      Body_At : Big;
   begin
      Ok := False;
      if F.Scalar then
         return;
      end if;
      Take (F, Stop, At_Pos, Path_Head, From, Ok);
      if not Ok or else not Has_Magic (Src, F, From) then
         Ok := False;
         return;
      end if;
      Content := Word_At (Src, F, From + Path_Magic'Length);
      Take (F, Stop, At_Pos, Content, Body_At, Ok);
      if not Ok or else not Components_Fill (Src, F, Body_At, Content) then
         Ok := False;
         return;
      end if;
      Row.Kind := Code (Path_Kind);
      Row.Text := Sub (F, From + Path_Head, Content);
      Path_Parts (Pool, Row, Parts, M);
      Ok := True;
   end Path_Value;

   procedure Plain_Value
     (Src    : Byte_Array;
      F      : Flat;
      Stop   : Big;
      At_Pos : in out Big;
      T      : Type_Row;
      Row    : in out Constant_Row;
      Ok     : out Boolean)
   with
     Pre  => Src'First = 0 and then Fits_Flat (Src, F) and then Stop in 0 .. F.Len and then At_Pos in 0 .. Stop,
     Post => At_Pos in At_Pos'Old .. Stop
   is
      Size : constant Scalar_Size := Size_Of (T.Code);
      From : Big;
      Len  : Big;
      Text_At : Big;
   begin
      Ok := False;
      if Size /= 0 then
         Take (F, Stop, At_Pos, Size, From, Ok);
         if Ok then
            Set_Value (Row, Number_At (Src, F, From, T.Code, Size));
         end if;
      elsif Is_Code (T.Code, Boolean_Code) then
         Take (F, Stop, At_Pos, Boolean_Len, From, Ok);
         if Ok then
            Row.Kind := Code (Boolean_Kind);
            Row.Integer := Lw.Table_Rows.I64 (Byte_At (Src, F, From));
         end if;
      elsif Is_Code (T.Code, String_Code) then
         Take (F, Stop, At_Pos, Word, From, Ok);
         if Ok then
            Len := Word_At (Src, F, From);
            Take (F, Stop, At_Pos, Len, Text_At, Ok);
            if Ok then
               Row.Kind := Code (Text_Kind);
               Row.Text := Sub (F, Text_At, Len);
            end if;
         end if;
      elsif Is_Code (T.Code, Measure_Code) then
         if T.A = Time_Stamp_Flavour then
            Take (F, Stop, At_Pos, Timestamp_Len, From, Ok);
            if Ok then
               Row.Kind := Code (Timestamp_Kind);
               Row.Integer := To_I64 (Be_Bytes (Src, F, From, Timestamp_Seconds));
               Row.Fraction := Be_Bytes (Src, F, From + Timestamp_Seconds, Timestamp_Seconds);
            end if;
         end if;
      elsif Is_Code (T.Code, Refnum_Code) then
         if Flattens_As_Word (T.A) then
            Take (F, Stop, At_Pos, Word, From, Ok);
            if Ok then
               Row.Kind := Code (Lw.Constant_Codes.Refnum_Kind);
               Row.Integer := Lw.Table_Rows.I64 (Word_At (Src, F, From));
            end if;
         end if;
      end if;
   end Plain_Value;

   procedure Value
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Stop     : Big;
      At_Pos   : in out Big;
      Of_Type : U32;
      Depth    : Depth_Level;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   is
      R : Big;
      T : Type_Row;
   begin
      Ok := False;
      if Depth > Max_Depth or else Big (Of_Type) >= Types'Length then
         return;
      end if;
      R := Lw.Type_Views.Resolve (Types, Big (Of_Type));
      T := Types (R);
      if Is_Code (T.Code, Path_Code) then
         Path_Value (Src, Pool, F, Stop, At_Pos, Row, Parts, M, Ok);
      elsif Is_Code (T.Code, Array_Code) then
         Array_Value (Types, Words, Pools, Src, Pool, F, Stop, At_Pos, R, T, Depth, Row, Elements, Dims, Parts, M, Ok);
      elsif Is_Code (T.Code, Cluster_Code) then
         Cluster_Value (Types, Words, Pools, Src, Pool, F, Stop, At_Pos, R, T, Depth, Row, Elements, Dims, Parts, M,
                        Ok);
      else
         Plain_Value (Src, F, Stop, At_Pos, T, Row, Ok);
      end if;
   end Value;

   procedure Whole
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Of_Type : U32;
      Len      : Big;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   with
     Pre  => Types'First = 0 and then Words'First = 0 and then Dims'First = 0 and then Parts'First = 0
       and then Src'First = 0 and then Pool'First = 0 and then Fits_Flat (Src, F) and then Len in 0 .. F.Len
       and then Fits_Made (M, Elements, Dims, Parts),
     Post => Fits_Made (M, Elements, Dims, Parts)
   is
      Saved  : constant Constant_Row := Row;
      Mark   : constant Made := M;
      At_Pos : Big := 0;
   begin
      Value (Types, Words, Pools, Src, Pool, F, Len, At_Pos, Of_Type, 0, Row, Elements, Dims, Parts, M, Ok);
      if Ok and then At_Pos = Len then
         return;
      end if;
      Ok := False;
      Row := Saved;
      M := (Elements => Mark.Elements, Dims => Mark.Dims, Parts => Mark.Parts, Failed => M.Failed);
   end Whole;

   procedure Typed
     (Types    : Type_Array;
      Words    : Word_Array;
      Pools    : Pool_Array;
      Src      : Byte_Array;
      Pool     : Byte_Array;
      F        : Flat;
      Of_Type : U32;
      Row      : in out Constant_Row;
      Elements : in out Constant_Row_Array;
      Dims     : in out Word_Array;
      Parts    : in out Text_Array;
      M        : in out Made;
      Ok       : out Boolean)
   is
      T    : Type_Row;
      Size : Scalar_Size;
      N    : Number;
   begin
      Ok := False;
      if Big (Of_Type) >= Types'Length then
         return;
      end if;
      T := Types (Lw.Type_Views.Resolve (Types, Big (Of_Type)));
      Size := Size_Of (T.Code);
      if Size /= 0 then
         if F.Len = 0 then
            return;
         end if;
         if F.Len > Size then
            if F.Len /= Size + Zero_Pad or else not All_Zero (Src, F, F.Len) then
               return;
            end if;
            N := Number_At (Src, F, 0, T.Code, Size);
         elsif F.Len < Size and then (Is_Code (T.Code, Sgl_Code) or else Is_Code (T.Code, Dbl_Code)) then
            return;
         elsif F.Len < Size then
            N := Number_At (Src, F, 0, Value_Of (U64_Code), F.Len);
         else
            N := Number_At (Src, F, 0, T.Code, Size);
         end if;
         if N.Is_Float and then not Finite (N.Bits) then
            return;
         end if;
         Set_Value (Row, N);
         Ok := True;
         return;
      end if;
      Whole (Types, Words, Pools, Src, Pool, F, Of_Type, F.Len, Row, Elements, Dims, Parts, M, Ok);
      if Ok then
         return;
      end if;
      if F.Len < Zero_Pad or else not All_Zero (Src, F, F.Len) then
         return;
      end if;
      Whole (Types, Words, Pools, Src, Pool, F, Of_Type, F.Len - Zero_Pad, Row, Elements, Dims, Parts, M, Ok);
   end Typed;

end Lw.Constant_Decode;
